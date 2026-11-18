const { before, after, beforeEach, test } = require("node:test");
const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { resolve } = require("node:path");
const { initializeTestEnvironment, assertFails, assertSucceeds } = require("@firebase/rules-unit-testing");
const { doc, collection, setDoc, getDoc, getDocs, updateDoc, deleteDoc, serverTimestamp } = require("firebase/firestore");

let env;
const id = "a".repeat(64);
const device = (db, uid = "alice", deviceId = id) => doc(db, `users/${uid}/devices/${deviceId}`);
const valid = () => ({ token: "fcm-device-token", platform: "android", updatedAt: serverTimestamp() });
const as = (uid) => env.authenticatedContext(uid).firestore();

before(async () => {
  const [host, port] = (process.env.FIRESTORE_EMULATOR_HOST || "127.0.0.1:8080").split(":");
  env = await initializeTestEnvironment({ projectId: "demo-roomie-notifications", firestore: {
    host, port: Number(port), rules: readFileSync(resolve(__dirname, "../../firestore.rules"), "utf8"),
  } });
});
beforeEach(async () => env.clearFirestore());
after(async () => { if (env) await env.cleanup(); });

test("owner can register, refresh, list and delete their device", async () => {
  const db = as("alice");
  await assertSucceeds(setDoc(device(db), valid()));
  await assertSucceeds(updateDoc(device(db), { token: "new-token", updatedAt: serverTimestamp() }));
  assert.equal((await assertSucceeds(getDoc(device(db)))).data().token, "new-token");
  await assertSucceeds(getDocs(collection(db, "users/alice/devices")));
  await assertSucceeds(deleteDoc(device(db)));
  // Cleanup is safe even if registration never succeeded.
  await assertSucceeds(deleteDoc(device(db)));
});

test("roommates and anonymous clients cannot read, register, modify or delete someone else's token", async () => {
  await setDoc(device(as("alice")), valid());
  for (const db of [as("bob"), env.unauthenticatedContext().firestore()]) {
    await assertFails(getDoc(device(db)));
    await assertFails(getDocs(collection(db, "users/alice/devices")));
    await assertFails(setDoc(device(db), valid()));
    await assertFails(updateDoc(device(db), { token: "stolen" }));
    await assertFails(deleteDoc(device(db)));
  }
});

test("invalid device shape, timestamp and platform are denied", async () => {
  const db = as("alice");
  for (const data of [
    { ...valid(), token: "" }, { ...valid(), token: 123 },
    { ...valid(), token: "x".repeat(4097) }, { ...valid(), platform: "web" },
    { ...valid(), updatedAt: 0 }, { ...valid(), recipientUid: "bob" },
  ]) await assertFails(setDoc(device(db), data));
  await assertFails(setDoc(device(db, "alice", "invalid-id"), valid()));
});

test("clients cannot forge or read delivery receipts", async () => {
  const db = as("alice");
  await assertFails(setDoc(doc(db, "notificationDeliveries/fake"), { sent: true }));
  await assertFails(getDoc(doc(db, "notificationDeliveries/fake")));
});
