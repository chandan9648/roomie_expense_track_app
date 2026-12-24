import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../theme.dart';
import 'ads.dart';

/// A slim standard banner (50 dp tall) with a close button beside it. Once
/// closed it stays hidden for [Ads.reshowAfter], then a fresh ad loads. It
/// takes no space until an ad has loaded, so a failed or blocked ad never
/// leaves an empty gap.
class BannerAdSlot extends StatefulWidget {
  const BannerAdSlot({super.key});

  @override
  State<BannerAdSlot> createState() => _BannerAdSlotState();
}

class _BannerAdSlotState extends State<BannerAdSlot> {
  BannerAd? _ad;
  bool _loaded = false;
  Timer? _reshowTimer;

  @override
  void initState() {
    super.initState();
    if (!Ads.supported) return;
    _scheduleOrLoad();
  }

  /// Loads now, or waits out the rest of the hide period if the banner was
  /// closed recently (the close time survives screen rebuilds).
  void _scheduleOrLoad() {
    final wait = Ads.bannerHiddenFor;
    if (wait == Duration.zero) {
      _load();
    } else {
      _reshowTimer?.cancel();
      _reshowTimer = Timer(wait, _load);
    }
  }

  Future<void> _load() async {
    await Ads.initialize();
    if (!mounted) return;

    _ad?.dispose();
    _ad = BannerAd(
      adUnitId: Ads.bannerUnitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          debugPrint('Banner failed to load: ${error.code} ${error.message}');
          ad.dispose();
          if (identical(_ad, ad)) _ad = null;
          if (mounted) setState(() => _loaded = false);
        },
      ),
    )..load();
  }

  void _close() {
    Ads.markBannerClosed();
    _ad?.dispose();
    setState(() {
      _ad = null;
      _loaded = false;
    });
    _scheduleOrLoad();
  }

  @override
  void dispose() {
    _reshowTimer?.cancel();
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (!_loaded || ad == null) return const SizedBox.shrink();
    return Container(
      height: ad.size.height.toDouble(),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.slate200)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 36),
          Expanded(
            child: Center(
              child: SizedBox(
                width: ad.size.width.toDouble(),
                height: ad.size.height.toDouble(),
                child: AdWidget(ad: ad),
              ),
            ),
          ),
          // Sits beside the ad, never on top of it, as AdMob policy requires.
          SizedBox(
            width: 36,
            child: IconButton(
              onPressed: _close,
              tooltip: 'Close ad',
              padding: EdgeInsets.zero,
              iconSize: 18,
              color: AppColors.slate500,
              icon: const Icon(Icons.close),
            ),
          ),
        ],
      ),
    );
  }
}
