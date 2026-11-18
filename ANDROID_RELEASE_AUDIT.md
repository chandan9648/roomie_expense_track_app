# Roomie Expense Track: Android release audit

## 18 November 2026: Indus version rejection follow-up

The portal rejected the uploaded APK with `higher version already present`.
The notification release reused universal version `1.1.1` / code `4004`.
Inspection of the currently available APKs found:

| APK | Version name | Version code |
| --- | --- | --- |
| Universal `app-release.apk` (before rebuild) | 1.1.1 | 4004 |
| `app-armeabi-v7a-release.apk` | 1.1.1 | 5004 |
| `app-arm64-v8a-release.apk` | 1.1.1 | 6004 |
| `app-x86_64-release.apk` | 1.1.1 | 8004 |

Flutter's ABI version offsets explain why incrementing only to `4005` would not
exceed every existing artifact. The new universal candidate is **1.1.2 (8005)**.
`pubspec.yaml` is the source of both Android version fields; do not override it
with an older `--build-number` when preparing the store upload.

The actual highest version in Indus is not exposed in the supplied screenshot.
`8005` exceeds all locally observed APK codes, but the portal's highest uploaded
code must still be below it. The existing package and original release signing
key are reused. Choose the new universal APK by its exact filename; selecting an
old split APK will upload that old version again. Notification server deployment
remains pending at the user's request; this version-only fix does not deploy it.

The new release build passed. `aapt` and output metadata confirm package
`com.roomiehisab_app`, version name `1.1.2`, version code `8005`, minimum SDK 24,
target SDK 36, and ARM 32-bit, ARM 64-bit and x86_64 libraries. `apksigner` verifies
the same SHA-256 certificate listed in the historical audit; `zipalign -c -P 16 4`
passes. The upload copy has an explicit versioned filename:

```text
build/app/outputs/flutter-apk/roomie-expense-track-1.1.2-8005.apk
SHA-256: 9B2F45533304B5993FA09DFDE187A18FE797254B77E76FF9B712EABCAE042C5C
```

Remove the old file from the existing Indus draft and select this file. This
follow-up prepares and verifies the APK; it does not upload or submit it.

The 14 November audit below is historical and describes the earlier candidate.

Audit date: 14 November 2026 (Asia/Kolkata).

## Release status

Candidate: **1.1.1 (4004)**, registered package **com.roomiehisab_app**.
The fresh signed universal APK was built and verified successfully.
Submission remains conditional on confirming the published PhonePe versionCode
and signing certificate. No upload or production Firebase operation was performed.

## Root cause and package identity

The supplied rejection identifies an uploaded APK with package
`com.roomieexpensetrack_app`, whereas the registered application is
`com.roomiehisab_app`. The checked-out source already had the registered
applicationId and namespace. Its Kotlin activity package also matched.
There are no product flavors, applicationId suffixes, or variant overrides.

Before cleaning, the existing universal APK also reported
`com.roomiehisab_app`, version `1.1.0` code `3`, and the expected local certificate.
The wrong uploaded package therefore cannot be reproduced from this checkout.
Uploading a different or stale artifact is a possible explanation, not a proven
history of how the rejected APK was produced. The new APK must be checked and
selected by its exact path rather than reusing an earlier download.

## Changes

| File | Change |
| --- | --- |
| `android/app/build.gradle.kts` | Remove release-to-debug signing fallback; always select release signing; validate the properties file, four required fields, and original keystore before release work; close the properties input stream. |
| `android/key.properties.example` | Add a template with empty passwords and instructions to reuse the original key. |
| `pubspec.yaml` | Change `1.1.0+3` to candidate `1.1.1+4004`; document the published-code confirmation requirement. |
| `README.md` | Correct Android Firebase guidance, distinguish existing Android/web projects, remove an unverified store-signing assurance, and explain split versionCodes. |
| `ANDROID_RELEASE_AUDIT.md` | Record audit evidence, checks, limits, and manual release steps. |

No application Dart code, screens, navigation, data models, Firestore rules,
Firebase configuration, icons, splash assets, dependencies, SDKs, or signing
keys were replaced. Existing signing credentials were not printed.

## Firebase

The existing JSON contains exactly one client for `com.roomiehisab_app`:

- Project: `roomiehisab-app`
- Android app ID: `1:239850930811:android:eee7fcad508e4fc3e818de`
- Sender/project number: `239850930811`
- Storage bucket: `roomiehisab-app.firebasestorage.app`

The Android Dart options match the JSON's app ID, project ID, sender ID,
storage bucket, and API key. The Android OAuth entry matches the registered
package and local release SHA-1. A web OAuth client for native Google sign-in
is present. Firebase initializes before the authentication/household controllers.
Authentication, Firestore, and Google sign-in remain registered Android plugins.
No Firebase Storage, Firebase Messaging, or local notification plugin is present
in the dependency graph; no notification feature was removed or invented.

The web options still use `roomiehisab`. `firebase.json` also retains older
FlutterFire metadata for that project and an older Android app ID. This metadata
is not the configuration selected by the Android release build; the build uses
`google-services.json` and Dart uses its explicit Android options. Neither project
ID nor any data was changed. Avoid rerunning FlutterFire from that stale metadata
without reviewing the intended platform/project mapping.

This verifies local configuration, not live Firebase service health. There was
no authenticated console inspection or production sign-in/write test. Confirm
Google authentication is enabled and use a test device/account to verify sign-in
and existing household reads. Do not deploy rules or migrate data for this fix.
The [Google services plugin documentation](https://firebase.google.com/docs/android/google-services-plugin-and-file)
explains how the package-matched JSON client becomes Android resources.

## Signing identity

The existing `android/key.properties` has all four required fields and points to
`android/app/roomiehisab-release.jks`. `keytool -list -v` confirmed a private-key
entry with alias `roomiehisab`, RSA 2048, and these fingerprints:

```text
SHA-1:   75:51:CA:E0:15:F9:DB:37:83:75:53:4B:82:72:F6:C8:B9:F5:10:D1
SHA-256: 6A:7B:FC:92:F9:C3:A9:B1:85:73:6F:14:99:56:E6:C9:95:9E:A7:B7:5E:76:8F:B2:6D:BA:DB:BF:8C:DF:37:87
```

These match the user-supplied SHA-1, existing README fingerprints, pre-clean local
APK, and JSON Android OAuth SHA-1. That is strong local continuity evidence;
it does not independently prove which certificate PhonePe's published APK uses.
Verify against that APK or the portal before submission. No new key was generated.

Release tasks now depend on `validateReleaseSigning`. Missing properties,
blank required credentials, or a missing keystore fail the release task.
Wrong passwords/aliases fail Android's signing validation. The release build
has no debug-signing fallback. Debug builds retain their existing configuration.

## Version evidence

Git history contains `1.1.0+2` and `1.1.0+3`. Pre-clean release metadata also
contained split APK codes `1003` (armeabi-v7a), `2003` (arm64-v8a), and `4003`
(x86_64). These are Flutter ABI offsets; `4` would not exceed those artifacts.
Candidate `1.1.1+4004` exceeds every observed local code and preserves the
`versionName+versionCode` convention.

**The published versionCode is unknown.** Local artifacts are not proof of what
was uploaded. Confirm the highest published APK code is below `4004`. If it is
`4004` or greater, set a higher code in `pubspec.yaml`, rebuild, and repeat the APK
checks. Never upload this candidate based only on the displayed `1.1.0` name.

## SDK, tools, permissions, and branding

| Component | Existing configuration retained |
| --- | --- |
| Flutter / Dart | Flutter 3.47.8 stable / Dart 3.13.7, using `C:/src/flutter` from Android local.properties |
| Android SDK | compile 36, target 36, min 24 (Android 7.0), inherited from installed Flutter |
| NDK | 28.2.13676358 |
| AGP / Gradle | 8.13.1 / 9.3.1 |
| Kotlin | 2.2.20 |
| Build JDK | Temurin 21.0.13 |
| App Java/Kotlin bytecode | Java 11 / JVM target 11 |
| Google services plugin | 4.4.2 |
| Locked Firebase packages | core 3.15.2, auth 5.7.0, Firestore 5.6.12 |

AGP 8.13 supports API 36.1 and requires at least Gradle 8.13 and JDK 17.
The installed Flutter validator accepts the existing AGP/Gradle pairing.
See [Android compatibility notes](https://developer.android.com/build/releases/agp-8-13-0-release-notes).
Flutter emits future-support warnings for AGP 8.13.1 and Kotlin 2.2.20, recommending
AGP 9.0.1 and Kotlin 2.3.20 for a future migration. These warnings do not justify
an unrelated major toolchain upgrade for this package/signing fix.

Target API 36 already exceeds the API 30 minimum in the public
[Indus update checklist](https://docstore.indusappstore.com/public/external/developerdashboard-static/cxInfographics3.pdf).
That public checklist cannot establish the current account-specific warning or
guarantee acceptance. Recheck the SDK warning after selecting the newly verified
APK in the portal; capture the exact warning if it persists.

The application label and Flutter branding are `Roomie Expense Track`.
The native launcher uses the existing `@drawable/wallet_splash` wallet vector;
adaptive mipmap assets also exist but are not selected by this manifest.
The existing native/Flutter splash configuration is preserved. MainActivity's
declared Kotlin package is correct even though its directory uses nested segments.

The release manifest retains INTERNET and legacy WRITE_EXTERNAL_STORAGE capped
at API 28 for exports. Dependencies add ACCESS_NETWORK_STATE, READ_GSERVICES,
and the app's signature-protected dynamic receiver permission. There is no
notification permission or messaging service in the app's own configuration.

The system PATH points to another Flutter installation under `Program Files (x86)`
whose batch launcher failed. Commands used the already configured `C:/src/flutter`
SDK explicitly. No Flutter installation or system PATH was changed.

## Validation results

- `flutter clean`: passed; previous build outputs removed.
- `flutter pub get`: passed; no dependency versions changed.
- `flutter analyze`: passed, no issues found.
- `flutter test`: passed, all 57 tests.
- Fresh `flutter build apk --release`: passed, Gradle completed in 141.2 seconds.
- Signing guard negative check: `:app:preReleaseBuild --offline` failed at
  `validateReleaseSigning` with the expected message when `key.properties` was
  temporarily absent. The original properties file was restored byte-for-byte
  in a finally block; the keystore stayed untouched.
- `aapt dump badging`: package `com.roomiehisab_app`, name `1.1.1`, code `4004`,
  compile/target SDK `36`, minimum `24`, label `Roomie Expense Track`, activity
  `com.roomiehisab_app.MainActivity`, ABIs `arm64-v8a`, `armeabi-v7a`, `x86_64`.
- Final APK resources contain the expected Firebase app ID, project ID, sender,
  storage bucket, API key, and Google web OAuth client ID. Generated Google
  services resources match the same Android JSON client.
- Final binary manifest is readable, resolves MainActivity correctly, and does
  not enable debuggable mode.
- `apksigner verify --verbose --print-certs`: passed, one RSA 2048 signer, v2
  signature verified. Its SHA-1 and SHA-256 match the existing keystore's
  fingerprints above. Other signature schemes were not present; v2 verification
  succeeds for this APK's supported Android versions. See the official
  [apksigner reference](https://developer.android.com/tools/apksigner).
- `zipalign -c -P 16 4`: passed. This checks ZIP placement of native libraries;
  it does not substitute for device testing of native code. See the official
  [zipalign reference](https://developer.android.com/tools/zipalign).
- `git diff --check`: passed. Dependency lockfile, toolchain configuration,
  original keystore, and Firebase configuration were unchanged.

Final artifact:

```text
build/app/outputs/flutter-apk/app-release.apk
Size: 60,445,233 bytes (57.6 MiB)
SHA-256: 4263EEDB53A65D412D6151C167DC988950CA7DF1720C9EDB2803CABA5E93AD04
```

The APK hash was unchanged after the signing guard check. Android output
metadata and generated local.properties both agree on `1.1.1` / `4004`.
The APK's freshness follows from the successful clean followed by the new build;
the earlier artifact was not reused. Build notes included dependency deprecated
API notices and the future AGP/Kotlin support warnings described above.

## Inspected files and evidence

Files read or searched for this audit (binary assets were inventoried rather
than redesigned):

- Root: `pubspec.yaml`, `pubspec.lock`, `README.md`, `.gitignore`,
  `analysis_options.yaml`, `firebase.json`, `firestore.rules`; Git status/history
  and historical pubspec versions. No applicable AGENTS.md was found in the
  workspace or its checked parent directories.
- Android build: `android/app/build.gradle.kts`, `android/build.gradle.kts`,
  `android/settings.gradle.kts`, `android/gradle.properties`,
  `android/gradle/wrapper/gradle-wrapper.properties`, `android/local.properties`,
  `android/key.properties` (values kept private), `android/app/google-services.json`,
  existing `android/app/roomiehisab-release.jks` certificate, generated wrapper
  launch output, and existing Kotlin error logs (latest log read).
- Android app: main/debug/profile `AndroidManifest.xml`,
  `android/app/src/main/kotlin/com/roomiehisab/app/MainActivity.kt`, generated
  `GeneratedPluginRegistrant.java`, `res/values/styles.xml`,
  `res/values-v31/styles.xml`, both `res/drawable*/launch_background.xml` files,
  `res/drawable/wallet_splash.xml`, adaptive launcher XMLs, launcher/splash/asset
  inventory, and generated release manifests/metadata.
- Flutter: `lib/firebase_options.dart`, `lib/main.dart`, `lib/core/branding.dart`,
  `lib/state/auth_controller.dart`, `lib/state/app_binding.dart`,
  `lib/state/household_controller.dart` (initialization/listener state),
  `lib/data/households.dart` (Firebase references/profile/household setup),
  `lib/ui/screens/splash_screen.dart`, and Firebase/package references throughout
  `lib/`. All existing tests under `test/` ran.
- Tools/artifacts: installed Flutter version metadata, FlutterExtension defaults,
  Flutter AGP compatibility validator, SDK/build-tools/platform inventory, JDK,
  pre-clean APK metadata/signature, and fresh release outputs.

## Manual submission steps

1. In the existing PhonePe/Indus listing for `com.roomiehisab_app`, confirm the
   published versionCode and certificate against this report. If unavailable,
   obtain the actual published APK and inspect it with aapt and apksigner.
2. Confirm the Firebase Google provider is enabled in `roomiehisab-app`; smoke-test
   the signed app on a device, especially login, existing household loading,
   synchronization, navigation, and PDF/Excel downloads. Installing an update
   over the published app is a useful signing/data-retention check once its
   identity is verified. No such device/production test is claimed here.
3. Replace the rejected file in the existing draft with the fresh universal
   `build/app/outputs/flutter-apk/app-release.apk` after all identity/code checks.
   It includes both ARM 32-bit and 64-bit libraries plus x86_64.
4. Check the portal's parsed package, code, name, signature, and SDK warning,
   complete release notes/listing requirements, and submit manually.
   The draft/published serving status is not changed by a local build.
