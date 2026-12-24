/// AdMob setup. Only Android is registered in AdMob, so every other platform
/// (web, iOS, desktop) simply shows no ads.
library;

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class Ads {
  Ads._();

  /// Real banner unit from the AdMob console (Roomie Expense Track, Android).
  static const _bannerUnitId = 'ca-app-pub-2936061581296806/6489803873';

  /// Google's public test banner. Debug and profile builds use it, because
  /// clicking your own real ads can get the AdMob account suspended.
  static const _testBannerUnitId = 'ca-app-pub-3940256099942544/9214589741';

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static String get bannerUnitId =>
      kReleaseMode ? _bannerUnitId : _testBannerUnitId;

  /// How long the banner stays hidden after the user closes it.
  static const reshowAfter = Duration(minutes: 5);

  static DateTime? _bannerClosedAt;

  static void markBannerClosed() => _bannerClosedAt = DateTime.now();

  /// Time left before a closed banner may show again; zero when it may show.
  static Duration get bannerHiddenFor {
    final closedAt = _bannerClosedAt;
    if (closedAt == null) return Duration.zero;
    final left = reshowAfter - DateTime.now().difference(closedAt);
    return left.isNegative ? Duration.zero : left;
  }

  static Future<InitializationStatus>? _init;

  /// Starts the Mobile Ads SDK once. Safe to call more than once.
  static Future<void> initialize() async {
    if (!supported) return;
    try {
      await (_init ??= MobileAds.instance.initialize());
    } catch (e) {
      _init = null;
      debugPrint('AdMob init failed: $e');
    }
  }
}
