# Roomie Expense Track (Flutter)

Shared flat expenses, settled fairly. This is the Flutter/Dart version of the original Next.js web app.
Android currently uses Firebase project **`roomiehisab-app`**; the existing web configuration uses
**`roomiehisab`**. These are separate projects. Preserve both configurations; do not switch projects
or assume their Firestore data is shared. See [ANDROID_RELEASE_AUDIT.md](ANDROID_RELEASE_AUDIT.md).

## Kya kya hai (features — sab web app jaisa)

- Google sign-in (native Android, Play services)
- Household banana, invite code se join karna, "Check code" preview, purane household me rejoin
- Expense add / edit / delete (sirf payer ya admin), admin kisi aur ke naam se bhi log kar sakta hai
- Month picker (← → aur dropdown, "All time"), Home / Expenses / Settle / Flat tabs
- Summary cards, roommates ke balance + progress bar, recent expenses
- "Who spent what" filter with per-person bars
- Settlement engine (integer paise, residual paise handling, minimum transfers) — exact port
- Former members ke expenses split se bahar, history me rahte hain
- Flat tab: invite code copy / naya code (admin), roommates ko admin/member banana, remove karna,
  flat ka naam badalna, household switch karna, household chhodna
- Export: **PDF** statement aur **Excel (.xlsx)** — share sheet se Downloads/Drive/WhatsApp me save
- Access-denied recovery (stale token retry), Firestore write timeouts, saare error messages
- Unit tests (`test/`) — settlements, money, dates, validation, invite, reports, xlsx/zip
- Firestore rules + emulator tests (`firestore.rules`, `functions/test/*.rules.js`)
- Android push notifications for roommates' expense, settlement and flat/member changes,
  including when the app is closed. See [NOTIFICATIONS.md](NOTIFICATIONS.md) for server deployment and phone setup.

Web-only cheezein jo Android par zaroori nahi thi, unki jagah native cheez lagi hai:
popup/redirect sign-in + in-app-browser check → native Google sign-in; browser download → Android share sheet;
Lenis smooth scroll → Flutter ka native scrolling.

## Project structure

```
lib/
  main.dart                 app start + screen routing
  firebase_options.dart     existing Android and web Firebase configurations
  core/                     pure logic: types, money, dates, validation, invite, errors,
                            settlements, reports, expense_draft
  data/households.dart      saare Firestore reads/writes (rules ke hisaab se)
  state/                    AuthController, HouseholdController (live listeners)
  export/                   PDF, XLSX, ZIP writers + save/share
  ui/                       theme, screens, widgets
android/                    Gradle (Kotlin DSL), manifest, launcher icons, signing
assets/logo.webp            app logo
```

## APK kaise banaye (step by step)

### 1. Tools install karo (ek baar)
- Flutter SDK (latest **stable**, 3.24 ya naya): https://docs.flutter.dev/get-started/install
- Android Studio (Android SDK ke liye). Phir `flutter doctor` chala ke sab ✓ kar lo.

### 2. Packages
```bash
cd roomie_hisab
flutter pub get
```

### 3. Existing Firebase Android configuration verify karo
1. Firebase console → project **roomiehisab-app** → Project settings → *Your apps* → existing Android app.
2. Package name: `com.roomiehisab_app`; app ID: `1:239850930811:android:eee7fcad508e4fc3e818de`.
   Do not create another app or replace the Firebase project for this release.
3. Existing release keystore ke fingerprints verify karo:
   - SHA-1: `75:51:CA:E0:15:F9:DB:37:83:75:53:4B:82:72:F6:C8:B9:F5:10:D1`
   - SHA-256: `6A:7B:FC:92:F9:C3:A9:B1:85:73:6F:14:99:56:E6:C9:95:9E:A7:B7:5E:76:8F:B2:6D:BA:DB:BF:8C:DF:37:87`
4. Authentication → Sign-in method → **Google** enabled ho.
5. `android/app/google-services.json` and `lib/firebase_options.dart` already match for Android.
   Only download replacement configuration from that same registered Android app if required.
   `firebase.json` retains older FlutterFire metadata for `roomiehisab`; do not run
   `flutterfire configure` against it without reviewing the separate project configurations.

### 4. APK build
```bash
flutter build apk --release --split-debug-info=build/symbols
```
Release APK me sirf phone wale CPU (arm64, armv7) hote hain aur native libraries compressed hoti hain.
`build/symbols` ko har release ke saath sambhal ke rakho: crash log padhne ke liye (`flutter symbolize`) chahiye.

APK yahan milega: `build/app/outputs/flutter-apk/app-release.apk` — phone me install karo ya Indus par daalo.

Chhota APK chahiye to: `flutter build apk --release --split-debug-info=build/symbols --split-per-abi` (har phone type ke liye alag APK).
Flutter adds ABI offsets to split APK versionCodes; compare actual APK codes before any later update.
Play Store/Indus ke liye AAB: `flutter build appbundle --release`.

## Signing (important)

`android/key.properties` + `android/app/roomiehisab-release.jks` se release APK sign hota hai.
The current candidate is `1.1.4+8007`; PhonePe Appstore already has `1.1.3 (8006)`.
Before uploading, confirm the highest uploaded Indus versionCode is lower than `8007` and its signing
certificate matches the fingerprints above. Local history alone cannot prove the published identity.
For this update, use the universal APK. The old split APKs from `1.1.1+4004` have
codes `5004`, `6004`, and `8004`; rebuilding a universal APK with code `4004` does
not exceed those uploads. Increase `pubspec.yaml` for each later store release.
Missing signing configuration now fails the release build. It never falls back to the debug key.
`android/key.properties.example` documents the required fields; use the original credentials.
Dono files `.gitignore` me hain — inhe GitHub par mat daalna, aur kahin safe backup rakhna.
Key kho gayi to app ka update kabhi nahi daal paoge.

## Tests
```bash
flutter test                      # Dart unit tests
npm.cmd --prefix functions test  # Notification backend tests
firebase.cmd emulators:exec --only firestore --project demo-roomie-notifications "npm.cmd --prefix functions run test:rules"
```

## Firestore rules deploy
Android project ke rules: `firebase deploy --project roomiehisab-app --only firestore:rules`.
Push notification functions aur device security rules deploy karne ke liye
[NOTIFICATIONS.md](NOTIFICATIONS.md) follow karein. Sirf APK install karne se server triggers deploy nahi hote.
