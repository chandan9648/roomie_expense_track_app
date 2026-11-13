import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import '../../core/branding.dart';
import '../theme.dart';
import 'primitives.dart';

/// Covers the app with a "no internet" screen while the phone is offline.
///
/// The app stays mounted underneath, so screens, forms and scroll positions
/// survive the outage and come back exactly as they were.
class OfflineGate extends StatefulWidget {
  const OfflineGate({super.key, required this.child});
  final Widget child;

  @override
  State<OfflineGate> createState() => _OfflineGateState();
}

class _OfflineGateState extends State<OfflineGate> {
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _sub;
  Timer? _retryTimer;
  bool _offline = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _sub = _connectivity.onConnectivityChanged.listen((_) => _check());
    _check();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }

  /// Wi-Fi or mobile data being "on" doesn't mean the internet works
  /// (captive portals, no balance), so confirm with a DNS lookup.
  Future<void> _check() async {
    if (_checking) return;
    setState(() => _checking = true);
    var online = false;
    try {
      final results = await _connectivity.checkConnectivity();
      if (!results.contains(ConnectivityResult.none)) {
        final hosts = await InternetAddress.lookup('firestore.googleapis.com')
            .timeout(const Duration(seconds: 5));
        online = hosts.isNotEmpty && hosts.first.rawAddress.isNotEmpty;
      }
    } catch (_) {
      online = false;
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _offline = !online;
    });

    // While offline, keep quietly re-checking: some networks recover
    // without the connectivity stream firing a new event.
    _retryTimer?.cancel();
    if (!online) _retryTimer = Timer(const Duration(seconds: 6), _check);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !_offline,
            child: AnimatedOpacity(
              opacity: _offline ? 1 : 0,
              duration: const Duration(milliseconds: 250),
              child: _offline ? _OfflineScreen(onRetry: _check, checking: _checking) : const SizedBox(),
            ),
          ),
        ),
      ],
    );
  }
}

class _OfflineScreen extends StatelessWidget {
  const _OfflineScreen({required this.onRetry, required this.checking});
  final VoidCallback onRetry;
  final bool checking;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.background,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Lottie.asset(
                    'assets/network_error.json',
                    width: 280,
                    fit: BoxFit.contain,
                    repeat: true,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'No internet connection',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '$appName needs the internet to sync your household. '
                    'Turn on mobile data or Wi-Fi — we\'ll reconnect automatically.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.slate600, height: 1.45),
                  ),
                  const SizedBox(height: 24),
                  AppButton(
                    label: 'Try again',
                    icon: Icons.refresh,
                    loading: checking,
                    expand: true,
                    onPressed: onRetry,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
