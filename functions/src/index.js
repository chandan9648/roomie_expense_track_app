const { initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { getMessaging } = require("firebase-admin/messaging");
const { onDocumentCreated, onDocumentWrittenWithAuthContext } = require("firebase-functions/v2/firestore");
const { setGlobalOptions } = require("firebase-functions/v2");
const logger = require("firebase-functions/logger");
const { expenseUpdate, settlementUpdate, householdUpdate, memberUpdate, sendUpdate } = require("./notifications");

initializeApp();
// roomiehisab-app's existing Firestore database is in nam5 (US multi-region).
setGlobalOptions({ region: "us-central1", maxInstances: 10, timeoutSeconds: 120 });
const db = getFirestore();

async function deliver(event, update) {
  try {
    await sendUpdate({ db, messaging: getMessaging(), eventId: event.id,
      eventTime: event.time, householdId: event.params.hid, update });
  } catch (error) {
    logger.error("Notification delivery requires retry", {
      eventId: event.id, householdId: event.params.hid,
      action: update?.action, error: error.message,
    });
    throw error;
  }
}

async function actorName(uid) {
  if (!uid) return "A roommate";
  return (await db.collection("users").doc(uid).get()).data()?.displayName || "A roommate";
}

// Expenses and their audit records are committed atomically by the app. Using
// the audit also identifies an admin acting on behalf of a different payer.
exports.notifyExpenseActivity = onDocumentCreated({
  document: "households/{hid}/auditLogs/{logId}", retry: true,
}, (event) => deliver(event, expenseUpdate(event.data?.data())));

// A settlement batch produces one notification, not one per archived expense.
exports.notifySettlement = onDocumentCreated({
  document: "households/{hid}/settlementRecords/{recordId}", retry: true,
}, (event) => deliver(event, settlementUpdate(event.data?.data(), event.params.recordId)));

exports.notifyHouseholdChange = onDocumentWrittenWithAuthContext({
  document: "households/{hid}", retry: true,
}, async (event) => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!before || !after || !event.authId) return;
  await deliver(event, householdUpdate(before, after, event.authId, await actorName(event.authId)));
});

exports.notifyMemberChange = onDocumentWrittenWithAuthContext({
  document: "households/{hid}/members/{memberId}", retry: true,
}, async (event) => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!event.authId) return;
  await deliver(event, memberUpdate(before, after, event.params.memberId, event.authId, await actorName(event.authId)));
});
