// Firebase configuration for RoomieHisab (project: roomiehisab).
//
// The web values below are the same public config the Next.js app used.
// The Android values match android/app/google-services.json; if the Android
// app is re-registered, update both (`flutterfire configure` does it for you).
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are only configured for Android and web.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyD2SCfk6CCkr3qswPaH8Rvt_BboukKTiJE',
    appId: '1:777022404684:web:f1638b9dbde14bdbd31ce9',
    messagingSenderId: '777022404684',
    projectId: 'roomiehisab',
    authDomain: 'roomiehisab.firebaseapp.com',
    storageBucket: 'roomiehisab.firebasestorage.app',
  );

  /// Values from android/app/google-services.json (com.roomiehisab.app).

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBeTN0XmZQ0p0g6vjAt_iCujpg_sEU63aA',
    appId: '1:777022404684:android:ff26160f2087592ad31ce9',
    messagingSenderId: '777022404684',
    projectId: 'roomiehisab',
    databaseURL: 'https://roomiehisab-default-rtdb.firebaseio.com',
    storageBucket: 'roomiehisab.firebasestorage.app',
  );
}
