// Firebase configuration for RoomieHisab.
// Android values match android/app/google-services.json.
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

  // Existing web app configuration.
  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyD2SCfk6CCkr3qswPaH8Rvt_BboukKTiJE',
    appId: '1:777022404684:web:f1638b9dbde14bdbd31ce9',
    messagingSenderId: '777022404684',
    projectId: 'roomiehisab',
    authDomain: 'roomiehisab.firebaseapp.com',
    storageBucket: 'roomiehisab.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyCGTvej5GzRcStYzJivCXX_1nX2_GD46G4',
    appId: '1:239850930811:android:eee7fcad508e4fc3e818de',
    messagingSenderId: '239850930811',
    projectId: 'roomiehisab-app',
    storageBucket: 'roomiehisab-app.firebasestorage.app',
  );
}
