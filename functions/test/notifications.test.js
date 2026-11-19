const { test } = require("node:test");
const assert = require("node:assert/strict");
const { expenseUpdate, settlementUpdate, householdUpdate, memberUpdate, messageFor, sendUpdate } = require("../src/notifications");

const now = 1805522400000;
const log = {
  actorUid: "alice", actorName: "Alice", action: "expense_added", entityId: "E1",
  details: { description: "Milk", amountPaise: 12550, paidBy: "bob" },
};

// A small transactional store exercises routing and retry behaviour without
// credentials, a live Firebase project or actually sending phone notifications.
class Store {
  constructor() { this.rows = new Map(); this.queue = Promise.resolve(); }
  collection(path) {
    return {
      doc: (id) => this.ref(`${path}/${id}`),
      get: async () => ({ docs: [...this.rows.keys()].filter((key) =>
        key.startsWith(`${path}/`) && !key.slice(path.length + 1).includes("/"))
        .map((key) => this.snapshot(key)) }),
    };
  }
  ref(path) {
    return {
      id: path.split("/").at(-1), path,
      collection: (name) => this.collection(`${path}/${name}`),
      get: async () => this.snapshot(path),
      set: async (data, options) => this.rows.set(path, options?.merge
        ? { ...this.rows.get(path), ...data } : data),
    };
  }
  snapshot(path) {
    return { id: path.split("/").at(-1), ref: this.ref(path), exists: this.rows.has(path), data: () => this.rows.get(path) };
  }
  runTransaction(fn) {
    const work = this.queue.then(() => fn({
      get: async (ref) => this.snapshot(ref.path),
      set: (ref, data, options) => this.rows.set(ref.path, options?.merge
        ? { ...this.rows.get(ref.path), ...data } : data),
      delete: (ref) => this.rows.delete(ref.path),
    }));
    this.queue = work.catch(() => {});
    return work;
  }
}

function fixture() {
  const db = new Store();
  db.rows.set("households/H1", { name: "Our flat" });
  for (const uid of ["alice", "bob", "carol"]) {
    db.rows.set(`households/H1/members/${uid}`, { joinedAt: now - 1000 });
    db.rows.set(`users/${uid}/devices/phone`, { token: `${uid}-phone`, platform: "android" });
  }
  db.rows.set("users/bob/devices/tablet", { token: "bob-tablet", platform: "android" });
  db.rows.set("households/H2/members/dave", { joinedAt: now - 1000 });
  db.rows.set("users/dave/devices/phone", { token: "dave-phone", platform: "android" });
  const calls = [];
  const messaging = { sendEach: async (messages) => {
    calls.push(messages);
    return { responses: messages.map(() => ({ success: true })) };
  } };
  const args = { db, messaging, eventId: "event-1", eventTime: new Date(now).toISOString(), householdId: "H1", update: expenseUpdate(log), now: () => now };
  return { db, calls, messaging, args };
}

test("expense add, edit and delete name the actual actor, including admin logging another payer's expense", () => {
  for (const [action, verb] of [["expense_added", "added"], ["expense_updated", "updated"], ["expense_deleted", "deleted"]]) {
    const update = expenseUpdate({ ...log, action });
    assert.match(update.body, new RegExp(`Alice ${verb} Milk`));
    assert.match(update.body, /125\.50/);
    assert.equal(update.actorUid, "alice");
  }
  assert.equal(expenseUpdate({ ...log, action: "unknown" }), null);
});

test("FCM payload requests a visible high-priority popup with a stable retry tag and private recipient route", () => {
  const message = messageFor(expenseUpdate(log), "H1", "Our flat", "event-1", "bob");
  assert.equal(message.notification.title, "New Expense Added");
  assert.ok(message.notification.body.includes("Our flat"));
  assert.equal(message.data.recipientUid, "bob");
  assert.equal(message.data.householdId, "H1");
  assert.equal(message.android.notification.channelId, "household_updates");
  assert.equal(message.android.priority, "high");
  assert.equal(message.android.notification.tag, message.data.eventId);
});

test("sends to every other member's devices, excludes actor and unrelated households, in both directions", async () => {
  const { calls, args } = fixture();
  await sendUpdate(args);
  assert.deepEqual(calls.flat().map((m) => m.token).sort(), ["bob-phone", "bob-tablet", "carol-phone"]);
  calls.length = 0;
  await sendUpdate({ ...args, eventId: "event-2", update: expenseUpdate({ ...log, actorUid: "bob", actorName: "Bob" }) });
  assert.deepEqual(calls.flat().map((m) => m.token).sort(), ["alice-phone", "carol-phone"]);
});

test("replayed and concurrent trigger deliveries do not resend completed notifications", async () => {
  const { calls, args } = fixture();
  await Promise.allSettled([sendUpdate(args), sendUpdate(args)]);
  await sendUpdate(args);
  assert.equal(calls.flat().length, 3);
});

test("only failed devices are retried after a partial messaging failure", async () => {
  const { calls, messaging, args } = fixture();
  let first = true;
  messaging.sendEach = async (messages) => {
    calls.push(messages);
    return { responses: messages.map((m) => first && m.token === "bob-phone"
      ? { success: false, error: { code: "messaging/server-unavailable" } }
      : { success: true }) };
  };
  await assert.rejects(sendUpdate(args), /retrying/);
  first = false;
  await sendUpdate(args);
  assert.deepEqual(calls[1].map((m) => m.token), ["bob-phone"]);
});

test("invalid tokens are removed while healthy phones continue receiving notifications", async () => {
  const { db, messaging, args } = fixture();
  messaging.sendEach = async (messages) => ({ responses: messages.map((m) => m.token === "bob-phone"
    ? { success: false, error: { code: "messaging/registration-token-not-registered" } }
    : { success: true }) });
  await sendUpdate(args);
  assert.equal(db.rows.has("users/bob/devices/phone"), false);
  assert.equal(db.rows.has("users/bob/devices/tablet"), true);
});

test("token refreshed during a send is preserved when the old token is rejected", async () => {
  const { db, messaging, args } = fixture();
  messaging.sendEach = async (messages) => {
    db.rows.set("users/bob/devices/phone", { token: "bob-new", platform: "android" });
    return { responses: messages.map((m) => m.token === "bob-phone"
      ? { success: false, error: { code: "messaging/registration-token-not-registered" } }
      : { success: true }) };
  };
  await sendUpdate(args);
  assert.equal(db.rows.get("users/bob/devices/phone").token, "bob-new");
});

test("membership and logout registration are rechecked before sending", async () => {
  const { db, calls, args } = fixture();
  const transaction = db.runTransaction.bind(db);
  db.runTransaction = (fn) => {
    db.rows.delete("households/H1/members/bob");
    db.rows.delete("users/carol/devices/phone");
    return transaction(fn);
  };
  await sendUpdate(args);
  assert.equal(calls.length, 0);
});

test("a transport exception releases claims for retry", async () => {
  const { messaging, calls, args } = fixture();
  const send = messaging.sendEach;
  messaging.sendEach = async () => { throw new Error("network"); };
  await assert.rejects(sendUpdate(args), /network/);
  messaging.sendEach = send;
  await sendUpdate(args);
  assert.equal(calls.flat().length, 3);
});

test("missing households and expired events never disclose old expense details", async () => {
  const { db, calls, args } = fixture();
  await sendUpdate({ ...args, eventTime: new Date(now - 25 * 3600000).toISOString() });
  db.rows.delete("households/H1");
  await sendUpdate(args);
  assert.equal(calls.length, 0);
});

test("flat, invite, member join/leave/removal/role and profile changes produce specific messages", () => {
  const before = { name: "Old", inviteCode: "OLD123" };
  const after = { name: "New", inviteCode: "NEW123" };
  const update = householdUpdate(before, after, "alice", "Alice");
  assert.match(update.body, /renamed the flat to New and changed the invite code/);
  assert.equal(update.body.includes("NEW123"), false);
  assert.equal(householdUpdate(before, before, "alice", "Alice"), null);
  const bob = { displayName: "Bob", role: "member", email: "bob@example.com", photoURL: null };
  assert.match(memberUpdate(null, bob, "bob", "bob", "Bob").body, /joined/);
  assert.match(memberUpdate(bob, null, "bob", "bob", "Bob").body, /left/);
  assert.match(memberUpdate(bob, null, "bob", "alice", "Alice").body, /Alice removed Bob/);
  assert.match(memberUpdate(bob, { ...bob, role: "admin" }, "bob", "alice", "Alice").body, /role to admin/);
  assert.match(memberUpdate(bob, { ...bob, displayName: "Robert" }, "bob", "bob", "Robert").body, /updated their profile/);
  assert.equal(memberUpdate(bob, bob, "bob", "bob", "Bob"), null);
});

test("settling many expenses produces one summary event", () => {
  const update = settlementUpdate({ actorUid: "alice", actorName: "Alice", expenseCount: 499,
    totalPaise: 10000, startDate: "2026-11-01", endDate: "2026-11-18" }, "S1");
  assert.match(update.body, /settled 499 expenses/);
  assert.equal(update.action, "settlement_cycle_started");
});

for (const action of ["expense_added", "expense_updated", "expense_deleted"]) {
  test(`${action} reaches all three other members and every device, excluding the actor`, async () => {
    const { db, calls, args } = fixture();
    db.rows.set("households/H1/members/dave", {});
    await sendUpdate({ ...args, update: expenseUpdate({ ...log, action }) });
    assert.deepEqual(calls.flat().map((m) => m.token).sort(), ["bob-phone", "bob-tablet", "carol-phone", "dave-phone"]);
  });
}

test("delayed triggers do not send historical activity to members who joined later", async () => {
  const { db, calls, args } = fixture();
  const snapshot = db.snapshot.bind(db);
  db.snapshot = (path) => ({ ...snapshot(path),
    createTime: { toMillis: () => path === "households/H1/members/bob" ? now + 1 : now - 1000 },
  });
  await sendUpdate(args);
  assert.deepEqual(calls.flat().map((m) => m.token), ["carol-phone"]);
});

test("fan-out stays within batch limits for a large group", async () => {
  const { db, calls, args } = fixture();
  for (let i = 0; i < 205; i++) {
    db.rows.set(`households/H1/members/roommate${i}`, {});
    db.rows.set(`users/roommate${i}/devices/phone`, { token: `phone-${i}`, platform: "android" });
  }
  await sendUpdate(args);
  assert.equal(calls.flat().length, 208);
  assert.ok(calls.every((batch) => batch.length <= 100));
});
