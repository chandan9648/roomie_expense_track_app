/// First screen of every launch. Starts on the same indigo as the native
/// Android launch screen, so the hand-over from Android to Flutter is seamless,
/// then brings in the logo, name and tagline while the session is checked.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/branding.dart';
import '../theme.dart';
import 'simple_screens.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  )..forward();

  late final Animation<double> _logoScale = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0, 0.62, curve: Curves.easeOutBack),
  ).drive(Tween(begin: 0.78, end: 1));
  late final Animation<double> _logoFade = CurvedAnimation(
      parent: _intro, curve: const Interval(0, 0.34, curve: Curves.easeOut));
  late final Animation<double> _textFade = CurvedAnimation(
      parent: _intro, curve: const Interval(0.24, 0.68, curve: Curves.easeOut));
  late final Animation<Offset> _textSlide = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0.24, 0.68, curve: Curves.easeOutCubic),
  ).drive(Tween(begin: const Offset(0, 0.18), end: Offset.zero));
  late final Animation<double> _footerFade = CurvedAnimation(
      parent: _intro, curve: const Interval(0.5, 0.9, curve: Curves.easeOut));

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final logo = (size.shortestSide * 0.3).clamp(88.0, 132.0);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: AppColors.indigo700,
      ),
      child: Scaffold(
        backgroundColor: AppColors.indigo600,
        body: Stack(
          children: [
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xFF5B4CF6),
                      AppColors.indigo600,
                      Color(0xFF312E81),
                    ],
                  ),
                ),
              ),
            ),
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0, -0.22),
                      radius: 0.78,
                      colors: [Color(0x443EA5FF), Color(0x003EA5FF)],
                    ),
                  ),
                ),
              ),
            ),
            // Soft background rings for depth.
            Positioned(
              top: -size.width * 0.35,
              right: -size.width * 0.3,
              child: _Ring(diameter: size.width * 0.9),
            ),
            Positioned(
              bottom: -size.width * 0.45,
              left: -size.width * 0.35,
              child: _Ring(diameter: size.width * 1.1),
            ),
            SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FadeTransition(
                        opacity: _logoFade,
                        child: ScaleTransition(
                          scale: _logoScale,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                  logo * LogoMark.cornerFactor + 6),
                              border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  width: 3),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.25),
                                  blurRadius: 30,
                                  offset: const Offset(0, 14),
                                ),
                                BoxShadow(
                                  color: const Color(0xFF8B83FF)
                                      .withValues(alpha: 0.32),
                                  blurRadius: 48,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            padding: const EdgeInsets.all(3),
                            child: LogoMark(size: logo),
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      FadeTransition(
                        opacity: _textFade,
                        child: SlideTransition(
                          position: _textSlide,
                          child: const Column(
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  appName,
                                  maxLines: 1,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 30,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                              ),
                              SizedBox(height: 8),
                              Text(
                                'Shared flat expenses, settled fairly.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Color(0xCCFFFFFF),
                                  fontSize: 15,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 28),
                  child: FadeTransition(
                    opacity: _footerFade,
                    child: Column(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: const SizedBox(
                            width: 120,
                            height: 4,
                            child: LinearProgressIndicator(
                              color: Colors.white,
                              backgroundColor: Color(0x33FFFFFF),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Split · Track · Settle',
                          style: TextStyle(
                            color: Color(0x99FFFFFF),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Ring extends StatelessWidget {
  const _Ring({required this.diameter});
  final double diameter;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: diameter,
        height: diameter,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withValues(alpha: 0.055),
          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        ),
      ),
    );
  }
}
