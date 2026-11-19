# Android push notifications

**Status (19 November 2026):** a read-only `functions:list` check against
`roomiehisab-app` returned an empty list: none of the notification functions are
deployed. Remote push cannot work until the backend is deployed. The earlier
audit recorded a billing-plan blocker; confirm Blaze and deployment permissions
before publishing. Billing and production resources were not changed by this
audit. See [APP_AUDIT_REPORT.md](APP_AUDIT_REPORT.md) for current verification
results. No Android phone/emulator was connected, so live delivery and restart
acceptance tests remain pending.

The app registers each signed-in Android installation with Firebase Cloud
Messaging (FCM). Cloud Functions send visible notification payloads when another
current member changes shared flat data. Android displays these while the app is
in the background or its process is closed; a native high-importance notification
channel displays the same popup while the app is open.

## Covered actions

- Expense added, edited or deleted, including an admin acting for another payer.
- Settlement cycle saved: one summary, without a notification for every archived expense.
- Flat renamed or invite code changed. The invite code itself is not included in the push.
- Member joined, left, removed, promoted/demoted, or their membership profile updated.

The actor is excluded. Other current members receive the update on all their
registered Android devices, including when another flat is open in the app.
Private account actions such as sign-in, exporting a report or changing the active
flat do not notify roommates.

Expense messages use the existing atomic audit records to identify the actual
actor, rather than guessing from the payer. Flat/member changes use Firestore's
authenticated event context. Expense writes made by old or third-party clients
that do not write audit records will not generate expense notifications.
Unchanged expense saves do not create activity. Transactional expense updates
cannot recreate a deleted expense; creates reuse an installation form's expense
ID on retry. Recipients are checked against current membership and its server
creation time, so delayed events do not disclose old activity to new members.

## Firebase project and deployment

Android uses **roomiehisab-app**, not the separate **roomiehisab** web project.
The existing Android database is `(default)` in `nam5`; these functions run in
`us-central1`. The old FlutterFire metadata in `firebase.json` is preserved. Always
pass the project explicitly; do not rerun `flutterfire configure` to deploy this feature.

Deployment changes the live Android Firebase project's security rules and adds
four server functions. Review the code and obtain deployment approval before
publishing. Firebase Functions requires the project's Blaze plan and the necessary
Cloud Build, Artifact Registry, Cloud Run, Eventarc and FCM APIs/permissions.
Do not upgrade billing or create a billing account automatically.

From the repository root, using Node.js 22 and a Firebase CLI signed into the
correct project:

```powershell
npm.cmd --prefix functions ci
npm.cmd --prefix functions run check
npm.cmd --prefix functions test
firebase.cmd emulators:exec --only firestore --project demo-roomie-notifications "npm.cmd --prefix functions run test:rules"
firebase.cmd deploy --project roomiehisab-app --only "functions:notifications,firestore:rules"
```

For receipt cleanup, enable a Firestore TTL policy on collection group
`notificationDeliveries`, field `expiresAt`, in the Android project's Firestore
console. Receipts expire after seven days. Without this policy delivery still
works, but the receipts remain stored.

After deployment, build the Android app with the existing release signing key:

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

Use an appropriately incremented store versionCode for the next published release
as described in `ANDROID_RELEASE_AUDIT.md`. Installing the updated app and opening
it while signed in registers each phone. Both roommates must allow notifications.
The dashboard bell opens connection status, Retry, and phone notification settings.

## Device privacy and delivery

- Tokens are stored at `users/{uid}/devices/{sha256(token)}`. Only that user can
  read/write their registrations. Other clients cannot send notifications or read
  delivery receipts. The Admin SDK looks up recipients from current membership.
- Token rotation is registered automatically. Resume retries registration and
  rechecks phone notification permissions. Logout deletes the registration while
  still authenticated and revokes the token; delivered notifications are cleared.
- Before sending, the server rechecks membership and device registration. Opening
  a notification checks its recipient account and current membership before
  switching flats. Revoked membership never grants access through a notification.
- Successful devices are recorded individually so transient retries target failed
  devices. Invalid FCM tokens are removed. Eventarc/FCM delivery is at least once:
  there is no atomic transaction between sending a push and saving its receipt.
  A stable Android notification tag coalesces an ambiguous retry into the same
  tray entry. Events older than 24 hours are dropped; receipts are leased to
  prevent concurrent trigger handlers sending the same device simultaneously.
- Foreground events and duplicate tap callbacks are deduplicated in the client.
  If token revocation fails during an account change, registration under the new
  account waits for successful revocation rather than reusing the old token.

## Two-phone acceptance check

1. Install the updated release on phones A and B, sign into different accounts,
   join the same flat, and allow notifications on each phone.
2. On A, add an expense: B should receive an actor/description/amount popup;
   A should not receive its own action. Repeat B to A.
3. Repeat edit/delete with the receiving app open, in the background, and swiped
   out of Recents. Test edits to expenses from a different month as well.
4. Tap the notification while the app is running and after a cold launch. It
   should open that flat's Activity tab. Flat/member updates open the Flat tab.
5. Test settlement, rename, invite rotation and member role changes. Settlement
   should produce one notification; unrelated flats must not receive it.
6. Sign B out: later changes must not notify B's old account on that phone.
   Sign in to a different account and verify it only receives its own flats.
7. Revoke a member or disable phone notifications; confirm subsequent updates
   are not shown. Re-enable notifications and return to the app to reconnect.

Android Settings **Force stop**, denied notification permission, Do Not Disturb,
offline devices and manufacturer battery restrictions can prevent or delay
popups. Force-stopped Android apps need to be reopened. A closed/swiped-away app
is supported; Android system restrictions cannot be overridden by the app.

References: [FCM Flutter receiving messages](https://firebase.google.com/docs/cloud-messaging/flutter/receive-messages),
[Firestore event authentication context](https://firebase.google.com/docs/functions/firestore-events#auth-context),
[Functions deployment setup](https://firebase.google.com/docs/functions/get-started).
