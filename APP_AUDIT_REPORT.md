# App audit and verification - 19 November 2026

The requested code changes are implemented locally. Remote notification delivery
still requires production deployment and device acceptance testing. This report
separates source review, automated verification, and tests that could not run.

## Architecture and confirmed notification blocker

The app uses permanent GetX controllers for Firebase Auth, household snapshots,
and installation FCM registrations. Mutations live in `lib/data/households.dart`.
Settlement arithmetic uses integer paise. Immutable expense audit records identify
the actual actor, including an admin recording another member's spending. The
existing four Cloud Functions send activity to private per-user device records.
Foreground presentation uses Kotlin; background presentation uses remote FCM
notification payloads.

Android uses **roomiehisab-app**. Web uses the separate **roomiehisab** project.
Both configurations were preserved. There is no iOS runner/configuration here.

This live read-only check succeeded:

```powershell
firebase.cmd functions:list --project roomiehisab-app --json --non-interactive
```

Result: `{"status":"success","result":[]}`. **No Cloud Functions are deployed
in the Android Firebase project.** This is a confirmed blocker for remote push.
An APK cannot deploy its server triggers. The previous notification document
recorded a billing-plan blocker; this audit did not change or inspect billing.

## Findings, causes, and fixes

| Area | Finding / root cause | Implemented change |
| --- | --- | --- |
| Authentication | Native persistence and an auth listener already existed; no startup logout was found. Reported phone behavior could not be reproduced without a device. Errors lacked a persisted-user fallback; explicit revocation checks were missing. | Seed from `currentUser`, wait for the first `idTokenChanges` event, preserve native persistence, and validate initially and on throttled resume. Web explicitly selects local persistence. |
| Revoked sessions | Auth streams alone do not discover every disabled/deleted account. | Reload the user and refresh the ID token. Explicit server rejection requires reauthentication; network failures retain login. No passwords or copied refresh tokens are stored. |
| Profile startup | Household listening waited for identity read/write completion. Initial profile creation could overwrite household fields another device had just written. | Attach profile snapshots first; refresh identity independently with a merge that never resets household selection/IDs. |
| Household state | Old household data remained while replacement snapshots loaded. | Clear prior members, expenses, household, and history when listeners change. Retain generation checks against stale asynchronous results. |
| Back navigation | No exit confirmation existed. | Add the exact requested title/message and Cancel/Exit App actions. Non-Home dashboard tabs return Home first. Pushed routes retain their normal back behavior; exit never signs out. |
| Logout | Screen callback types erased the asynchronous logout contract. | Preserve `Future<void>` through screens, await notification cleanup and Firebase sign-out, and guard concurrent sign-in/logout. |
| Notification deployment | Live Firebase lists no deployed functions. | Confirmed deployment status and documented the exact deployment steps below. No production/billing mutation was performed. |
| Token account isolation | An auth-driven logout could leave the installation registered to its previous account. | Serialize revocation and registration. Revoke on account changes; block new-account registration until failed revocation succeeds. Keep permission handling, rotation, multiple devices, retries, and invalid-token cleanup. |
| Duplicate callbacks | Foreground delivery and native/FCM taps could repeat presentation/navigation. | Bound the foreground event cache, deduplicate handled taps, and use Android only-alert-once presentation with stable event tags. |
| Recipients / performance | The existing backend excluded the real actor and checked membership, but delayed events could include later joiners. Device claims were sequential. | Check server membership creation time and current membership, exclude the actor on add/edit/delete, and claim devices concurrently in bounded batches. Retain per-device delivery receipts and retries. |
| Expense messages | Titles were generic flat updates. | Add New Expense Added / Expense Updated / Expense Deleted titles, with actor, amount, expense, and household context. Add contextual backend failure logging without logging tokens. |
| Duplicate expenses | Retrying a timed-out add generated another expense ID. | Reuse the form's expense ID and creation timestamp; transactional create accepts an already-saved identical document. The creation audit ID is stable. |
| Expense edit/delete races | `set` could recreate a deleted expense; deletion logged potentially stale form data. | Read transactionally, reject edits to deleted expenses, skip unchanged saves, and log current details when deleting. Audit and expense still commit atomically. |
| Household creation | Two-stage setup could leave an orphan household. | Batch household, creator membership, invite, and active profile together; authorize bootstrap using `getAfter`. |
| Invite rotation | Prior invite deletion was separate and errors were swallowed. Rules did not compare a redeemed code with the household's active code. | Rotate/delete atomically and require the current household code during a join. Stale rows no longer authorize membership. |
| Member administration | Creator protections existed only in UI. Creator leave stayed blocked after promoting a successor. | Rules reject another admin removing/demoting the creator. Creator leave checks for another admin before leaving a populated household. |
| Forged activity | An unchanged standalone update audit could generate false activity. | Require an actual before/after expense change, in addition to actor authorization, matching details, and immutable history. |
| UI lifecycle | Date/clipboard callbacks could update disposed widgets. Removed households could remain “Loading...” indefinitely. | Add mounted checks, save/download guards, save-time back protection, and filter inaccessible households after name loading completes. |
| Offline dialogs | The connectivity overlay covered the Navigator, including its exit dialog. | Move the overlay inside the root route so confirmation dialogs stay visible and actionable; add a regression test using the actual app root while offline. |
| Test tooling | The legacy TypeScript/Vitest suite had no runnable package setup; one fixture referenced the wrong expense ID. | Migrate its assertions into the existing Node runner, correct the fixture, add regressions, and serialize emulator suites. No dependency was added. |

## Authentication and notification behavior

Native Firebase Auth owns session persistence. The app does not attempt Google
login on each launch or clear authentication when closing the activity. The
splash waits for the first auth result. Token changes for the same UID do not
reset household subscriptions. Firebase documents native persistence and the
reload requirement for disabled/deleted users in its
[Flutter authentication guide](https://firebase.google.com/docs/auth/flutter/start).

Authorized expense transactions commit the changed expense and immutable actor
audit together. Their Cloud Function reads current household membership, excludes
the actor UID, and loads every remaining member's devices. Membership and token
registration are checked again when claiming delivery. This also handles admins
acting on another payer's behalf: the actual actor is excluded, rather than the
payer. Settlement operations retain one summary notification. Flat/invite and
member join/leave/removal/role/profile changes retain their existing triggers.

FCM sends visible high-priority payloads using the existing `household_updates`
channel. Android displays background/terminated notifications. The existing
Kotlin bridge displays foreground notifications. Taps validate recipient account
and server membership before selecting the group: expense/settlement taps open
Activity, and flat/member taps open Flat. Private per-device receipts skip
completed sends, retry temporary failures, and clean invalid registrations.
Push transport failures cannot roll back an already committed expense.

FCM and Firestore do not commit atomically. Delivery is at least once; stable
tags, receipts, and caches reduce duplicates but do not provide exact-once
transport. Old/third-party clients that omit audit records do not trigger this
audit-based expense pipeline. Existing expense/settlement history is preserved.

## Tests actually performed

| Check | Actual result |
| --- | --- |
| Flutter analyzer | **Passed**, no issues found. |
| Full Flutter suite | **80 passed**. Existing money/date/validation/report/XLSX/ZIP/settlement tests plus auth, exit, offline exit, token lifecycle, permissions, account changes, and notification taps. |
| Backend syntax checks | **Passed**, both function source files. |
| Backend notification tests | **17 passed**. Four-member add/edit/delete exclusion, multiple devices, unrelated groups, invalid tokens, replay/concurrency, partial failures, delayed-member exclusion, and bounded fan-out to 208 devices. These use an in-memory store rather than live FCM. |
| Firestore emulator tests | **83 passed**, zero failed. Profiles, memberships, invites, expense shape/authorization, atomic audit records, history, devices, and private receipts. Permission-denied messages are expected in rejection tests. |
| Release APK | Final source rebuild **passed** in 63.1 seconds. Artifact: `build/app/outputs/flutter-apk/app-release.apk` (57.9 MB as reported by Flutter). |
| Live deployment inspection | Read-only function list succeeded; no functions deployed. |
| Android device discovery | `adb devices -l` succeeded; no connected devices. |
| Diff whitespace | `git diff --check` passed. |

The initial expanded analyzer run caught style issues and test doubles
implementing SDK-sealed interfaces; those were corrected or narrowly annotated
in test code. The final analyzer reported no issues. The first exit test run
also exposed an incorrectly scoped test platform override; the tests now use
Flutter's platform variant mechanism and pass.

Run from the repository root:

```powershell
flutter analyze --no-pub
flutter test --no-pub
npm.cmd --prefix functions run check
npm.cmd --prefix functions test
firebase.cmd emulators:exec --only firestore --project demo-roomie-notifications "npm.cmd --prefix functions run test:rules"
flutter build apk --release --no-pub
```

This machine's PATH Flutter launcher is broken. Actual checks used the existing
SDK from `android/local.properties`: `C:\src\flutter\bin\flutter.bat`.
PowerShell script policy requires the `npm.cmd` and `firebase.cmd` wrappers.
SDK/emulator cache access required elevated tool permissions. The build reports
upcoming Flutter compatibility warnings for the existing AGP 8.13.1 and Kotlin
2.2.20; a build-tool migration was not introduced as part of these application
fixes.

## Firebase and platform configuration still required

Publish the changed rules **before installing this build**: atomic household
bootstrap requires the new `getAfter` authorization. No new expense document
fields or composite indexes are required. Existing project IDs, package name,
signing configuration, and release version were preserved.
The local artifact remains `1.1.2+8005`; before a store upload, compare the
published versionCode and increment it if that code has already been used.

After verifying Blaze and deployment authorization for **roomiehisab-app**:

```powershell
npm.cmd --prefix functions ci
npm.cmd --prefix functions run check
npm.cmd --prefix functions test
firebase.cmd deploy --project roomiehisab-app --only "functions:notifications,firestore:rules"
```

Deploy `notifyExpenseActivity`, `notifySettlement`, `notifyHouseholdChange`, and
`notifyMemberChange`. They use Node.js 22, the existing `(default)` Firestore
database in `nam5`, and `us-central1`. Verify Cloud Build, Artifact Registry,
Cloud Run, Eventarc, and FCM APIs/permissions. Enable Firestore TTL for collection
group `notificationDeliveries`, field `expiresAt`, to clean receipts after seven
days. No Firebase Admin credential was added to Flutter. No billing upgrade,
function deployment, or live rule publication was performed during this audit.

Android already declares `POST_NOTIFICATIONS`, the default FCM channel/icon/color,
and a high-importance channel. Android 13+ users must grant permission and each
signed-in installation must open once to register. No extra manifest permission
was required. Heads-up presentation follows phone/channel/Do Not Disturb settings.

iOS remains unconfigured. It requires an iOS runner, matching Firebase app,
Apple signing, APNs credentials uploaded to Firebase, push/background
capabilities, iOS permission/presentation handling, and device validation. This
audit does not claim iOS support or APNs delivery is complete.

## Device acceptance checks remaining

No phone/emulator was connected, so the following are **not tested**: actual
Google account login/registration, close/reopen authentication, force-stop and
reopen, device reboot, notification heads-up/tray behavior, background/terminated
FCM delivery, and a complete visual/button smoke test of every screen.

Use four accounts in one group plus a second device for one recipient. Add,
edit, and delete: the actor must receive nothing and all three other members
must receive the event on their devices. Repeat foreground/background/swiped
away; test cold/warm taps, removal, permissions, token rotation, logout, and
account switches. Verify saved Firebase UID/household after close, force-stop,
and reboot. Verify Cancel/Exit App and normal back from tabs/sheets/routes.
Smoke-test profile display, create/join/invites, member administration,
expenses, balances, settlements/history, PDF/XLSX download/open, offline
recovery, and multi-device synchronization.

Android Settings **Force stop** prevents remote delivery until reopening the
app; this differs from swiping a normal app process away. This restriction is
documented in [Firebase's Flutter receiving guide](https://firebase.google.com/docs/cloud-messaging/flutter/receive-messages)
and cannot be bypassed by application code. The deployment and phone checks
remain necessary before claiming production acceptance.

## Files changed

| Files | Purpose |
| --- | --- |
| `lib/main.dart`, `lib/state/auth_controller.dart` | Session bootstrap, web persistence, validation, and root exit coverage. |
| `lib/state/household_controller.dart` | Independent profile startup and clearing stale data. |
| `lib/state/notification_controller.dart` | Account token isolation, presentation/tap deduplication, testable Firebase clients. |
| `lib/data/households.dart` | Atomic setup/rotation, transactional expense changes, creator leave validation. |
| `lib/ui/widgets/app_exit_guard.dart` (new) | Android exit confirmation. |
| `lib/ui/screens/dashboard_screen.dart`, `onboarding_screen.dart`, `simple_screens.dart` | Async logout contract and dashboard back handling. |
| `lib/ui/widgets/expense_form_sheet.dart`, `export_sheet.dart`, `household_panel.dart`, `settlement_cycle_sheet.dart` | Retry identity, mounted/save guards, switch/leave UX. |
| `android/app/src/main/kotlin/com/roomiehisab/app/HouseholdNotifications.kt` | Only-alert-once foreground presentation. |
| `firestore.rules` | Atomic bootstrap, active invite checks, creator protection, actual-change audit checks. |
| `functions/src/index.js`, `functions/src/notifications.js` | Retry logging, expense titles, bounded concurrent fan-out, recipient creation-time checks. |
| `functions/test/notifications.test.js`, `functions/test/households.rules.js`, `functions/package.json` | Backend and security regression coverage using existing dependencies. The household suite replaces `firebase_rules_tests/rules/firestore.rules.test.ts` and its unused Vitest config. |
| `test/auth_controller_test.dart`, `test/app_exit_guard_test.dart`, `test/notification_controller_test.dart` (new) | Session, navigation, tokens, permissions, and routing regressions. |
| `README.md`, `NOTIFICATIONS.md`, `APP_AUDIT_REPORT.md` | Working test commands, deployment findings, configuration and verification report. |

The existing integer settlement algorithm and rounding behavior were preserved
and tested. No package dependency was added or removed.
