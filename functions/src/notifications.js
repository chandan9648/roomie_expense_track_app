const { createHash } = require("node:crypto");

const CHANNEL_ID = "household_updates";
const invalidTokens = new Set([
  "messaging/registration-token-not-registered",
  "messaging/invalid-registration-token",
]);
const hash = (value) => createHash("sha256").update(value).digest("hex");
const clean = (value, limit = 80) => String(value || "").replace(/[\r\n]+/g, " ").slice(0, limit);
const money = (paise) => new Intl.NumberFormat("en-IN", {
  style: "currency", currency: "INR", maximumFractionDigits: 2,
}).format(paise / 100);

function expenseUpdate(log) {
  const verbs = { expense_added: "added", expense_updated: "updated", expense_deleted: "deleted" };
  const verb = verbs[log?.action];
  if (!verb || !log.actorUid || !log.details?.description || !Number.isInteger(log.details.amountPaise)) return null;
  return {
    actorUid: log.actorUid,
    title: { expense_added: "New Expense Added", expense_updated: "Expense Updated", expense_deleted: "Expense Deleted" }[log.action],
    body: `${clean(log.actorName) || "A roommate"} ${verb} ${clean(log.details.description)} (${money(log.details.amountPaise)}).`,
    action: log.action, entityId: log.entityId, tab: "activity",
  };
}

function settlementUpdate(record, id) {
  if (!record?.actorUid) return null;
  return {
    actorUid: record.actorUid,
    body: `${clean(record.actorName) || "A roommate"} settled ${record.expenseCount} expenses (${money(record.totalPaise)}) for ${clean(record.startDate)} to ${clean(record.endDate)}.`,
    action: "settlement_cycle_started", entityId: id, tab: "activity",
  };
}

function householdUpdate(before, after, actorUid, actorName) {
  if (!before || !after || !actorUid) return null;
  const changes = [];
  if (before.name !== after.name) changes.push(`renamed the flat to ${clean(after.name, 60)}`);
  if (before.inviteCode !== after.inviteCode) changes.push("changed the invite code");
  if (!changes.length) return null;
  return {
    actorUid, body: `${clean(actorName) || "A roommate"} ${changes.join(" and ")}.`,
    action: "household_updated", entityId: "", tab: "flat",
  };
}

function memberUpdate(before, after, memberId, actorUid, actorName) {
  if (!actorUid) return null;
  const actor = clean(actorName) || "A roommate";
  const target = clean((after || before)?.displayName) || "A roommate";
  let body;
  let action;
  if (!before && after) {
    body = `${target} joined the flat.`;
    action = "member_joined";
  } else if (before && !after) {
    body = actorUid === memberId ? `${target} left the flat.` : `${actor} removed ${target} from the flat.`;
    action = "member_removed";
  } else if (before && after && before.role !== after.role) {
    body = `${actor} changed ${target}'s role to ${after.role === "admin" ? "admin" : "member"}.`;
    action = "member_role_updated";
  } else if (before && after && ["displayName", "email", "photoURL"].some((key) => before[key] !== after[key])) {
    body = `${actor} updated ${actorUid === memberId ? "their" : `${target}'s`} profile.`;
    action = "member_updated";
  } else return null;
  return { actorUid, body, action, entityId: memberId, tab: "flat" };
}

function messageFor(update, householdId, householdName, eventId, recipientUid) {
  return {
    notification: {
      title: update.title || `${clean(householdName, 60) || "Your flat"} · Update`,
      body: `${update.body} (${clean(householdName, 60) || "Your flat"})`,
    },
    data: {
      householdId, eventId: hash(eventId), recipientUid,
      action: update.action, entityId: String(update.entityId || ""), tab: update.tab,
    },
    android: {
      priority: "high", ttl: 24 * 60 * 60 * 1000,
      notification: {
        channelId: CHANNEL_ID, icon: "ic_notification", color: "#0F766E",
        sound: "default", defaultVibrateTimings: true,
        tag: hash(eventId), visibility: "private",
      },
    },
  };
}

/**
 * Trusted server fan-out. Membership is read for each event, never taken from
 * client-supplied recipient IDs or public topics. Per-device delivery receipts
 * skip successes on Eventarc retries; Android tags coalesce ambiguous retries.
 * FCM and Firestore cannot commit atomically, so transport remains at-least-once.
 */
async function sendUpdate({ db, messaging, eventId, eventTime, householdId, update, now = Date.now }) {
  if (!update) return;
  const time = Date.parse(eventTime);
  if (!Number.isFinite(time) || now() - time > 24 * 60 * 60 * 1000) return;
  const household = db.collection("households").doc(householdId);
  const [flat, members] = await Promise.all([household.get(), household.collection("members").get()]);
  if (!flat.exists) return;
  const recipients = members.docs.filter((m) => m.id !== update.actorUid &&
    (!m.createTime || m.createTime.toMillis() <= time));
  const devices = (await Promise.all(recipients.map(async (member) => {
    const registrations = await db.collection("users").doc(member.id).collection("devices").get();
    return registrations.docs.map((registration) => ({ uid: member.id, registration }));
  }))).flat();

  // Send in bounded batches, comfortably inside the FCM 500-message limit.
  let retryNeeded = false;
  for (let start = 0; start < devices.length; start += 100) {
    const claimed = [];
    await Promise.all(devices.slice(start, start + 100).map(async (device) => {
      const receipt = db.collection("notificationDeliveries").doc(hash(`${eventId}:${device.uid}:${device.registration.id}`));
      const lease = hash(`${now()}:${Math.random()}:${eventId}`);
      const claim = await db.runTransaction(async (tx) => {
        const [existing, membership, registration] = await Promise.all([
          tx.get(receipt), tx.get(household.collection("members").doc(device.uid)), tx.get(device.registration.ref),
        ]);
        if (existing.data()?.sent || !membership.exists || !registration.exists ||
            (membership.createTime && membership.createTime.toMillis() > time)) return "skip";
        const data = registration.data();
        if (data.platform !== "android" || typeof data.token !== "string" || !data.token) return "skip";
        if (existing.data()?.leaseUntil > now()) return "busy";
        tx.set(receipt, { lease, leaseUntil: now() + 300000, expiresAt: new Date(now() + 7 * 86400000) });
        return { token: data.token };
      });
      if (claim === "busy") { retryNeeded = true; return; }
      if (claim === "skip") return;
      claimed.push({ ...device, receipt, lease, token: claim.token });
    }));
    if (!claimed.length) continue;
    let responses;
    try {
      ({ responses } = await messaging.sendEach(claimed.map((device) => ({
        ...messageFor(update, householdId, flat.data().name, eventId, device.uid), token: device.token,
      }))));
    } catch (error) {
      await Promise.all(claimed.map((device) => device.receipt.set({ leaseUntil: 0 }, { merge: true })));
      throw error;
    }
    await Promise.all(responses.map(async (response, i) => {
      const device = claimed[i];
      const invalid = invalidTokens.has(response.error?.code);
      if (!response.success && !invalid) retryNeeded = true;
      await db.runTransaction(async (tx) => {
        const receipt = await tx.get(device.receipt);
        if (receipt.data()?.lease !== device.lease) return;
        if (invalid) {
          // Do not erase a token refreshed while the send was in flight.
          const registration = await tx.get(device.registration.ref);
          if (registration.data()?.token === device.token) tx.delete(device.registration.ref);
        }
        tx.set(device.receipt, { sent: response.success || invalid, leaseUntil: 0 }, { merge: true });
      });
    }));
  }
  if (retryNeeded) throw new Error("Some push deliveries need retrying");
}

module.exports = { expenseUpdate, settlementUpdate, householdUpdate, memberUpdate, messageFor, sendUpdate };
