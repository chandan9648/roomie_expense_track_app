import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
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
  const OfflineGate({super.key, required this.child, this.probe});
  final Widget child;

  /// Whether the internet is reachable. Replaced in tests only.
  final Future<bool> Function()? probe;

  @override
  State<OfflineGate> createState() => _OfflineGateState();
}

/// The servers the app depends on. Reaching either one proves the internet works.
const _probeHosts = ['firestore.googleapis.com', 'www.googleapis.com'];
const _probeTimeout = Duration(seconds: 8);

Future<bool> _reachesInternet() async {
  if (kIsWeb) return true; // Browsers have no raw sockets to probe with.
  await for (final reached in Stream.fromFutures(_probeHosts.map(_connects))) {
    if (reached) return true;
  }
  return false;
}

Future<bool> _connects(String host) async {
  try {
    final socket = await Socket.connect(host, 443, timeout: _probeTimeout);
    socket.destroy();
    return true;
  } catch (_) {
    return false;
  }
}

class _OfflineGateState extends State<OfflineGate> with WidgetsBindingObserver {
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _sub;
  Timer? _retryTimer;
  bool _offline = false;
  bool _checking = false;
  List<ConnectivityResult>? _networks;

  /// Identifies the newest check, so a failure from an older one is ignored.
  int _run = 0;
  int _failures = 0;

  /// A single failed check is normal while a phone joins Wi-Fi or switches
  /// networks, so the screen appears only once a second check fails too.
  static const _failuresBeforeOffline = 2;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sub = _connectivity.onConnectivityChanged.listen(_onNetworksChanged);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }

  void _onNetworksChanged(List<ConnectivityResult> networks) {
    // Android also reports signal-strength changes; those need no new check
    // unless we are waiting to come back online.
    final changed = !listEquals(networks, _networks);
    _networks = networks;
    if (changed || _offline) _check();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _failures = 0;
      _check();
    } else if (state == AppLifecycleState.paused) {
      // Android cuts background apps off the network. Failures seen there say
      // nothing about the connection the user will come back to.
      _run++;
      _retryTimer?.cancel();
    }
  }

  /// Wi-Fi or mobile data being "on" doesn't mean the internet works
  /// (captive portals, no balance), so confirm by reaching a server.
  ///
  /// A new check always starts, even with one in flight: that one may still be
  /// waiting on a network the phone has already left.
  Future<void> _check() async {
    final run = ++_run;
    _retryTimer?.cancel();
    setState(() => _checking = true);
    final online = await _isOnline();
    if (!mounted || (run != _run && !online)) return;
    setState(() {
      if (run == _run) _checking = false;
      _failures = online ? 0 : _failures + 1;
      if (online) {
        _offline = false;
      } else if (_failures >= _failuresBeforeOffline) {
        _offline = true;
      }
    });

    // Keep quietly re-checking: some networks recover without the
    // connectivity stream firing a new event.
    if (!online) {
      _retryTimer = Timer(Duration(seconds: _offline ? 4 : 2), _check);
    }
  }

  Future<bool> _isOnline() async {
    try {
      final networks = await _connectivity.checkConnectivity();
      if (networks.contains(ConnectivityResult.none)) return false;
    } catch (_) {
      // The plugin could not tell; the probe below decides.
    }
    return (widget.probe ?? _reachesInternet)();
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
