import 'package:flutter/material.dart';
import 'package:flutter_svg/svg.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/remote/env.dart';
import 'package:toefl/remote/local/shared_pref/auth_shared_preferences.dart';
import 'package:toefl/remote/local/shared_pref/onboarding_shared_preferences.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

import '../routes/route_key.dart';

class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    if (Env.useMockApi) {
      final profile = await StudyRepository.instance.getProfile();
      await Future.delayed(const Duration(milliseconds: 700));
      if (!mounted) return;
      if (profile.onboardingDone) {
        Navigator.of(context).pushReplacementNamed(RouteKey.main);
      } else {
        Navigator.of(context).pushReplacementNamed(RouteKey.onBoarding);
      }
      return;
    }

    final OnBoardingSharedPreference onBoardingSharedPreference =
        OnBoardingSharedPreference();
    bool isOnAppInit = await onBoardingSharedPreference.isOnInit();

    if (isOnAppInit) {
      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed(RouteKey.onBoarding);
    } else {
      final AuthSharedPreference authSharedPreference = AuthSharedPreference();
      final isVerified = await authSharedPreference.getVerifiedAccount();
      await authSharedPreference.getBearerToken().then((value) async {
        final bool isLogin = (value ?? "").isNotEmpty;
        await Future.delayed(const Duration(seconds: 1));
        if (mounted) {
          if (isLogin && isVerified) {
            Navigator.of(context).pushReplacementNamed(RouteKey.main);
          } else {
            Navigator.of(context).pushReplacementNamed(RouteKey.login);
          }
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFF7FAFF), Color(0xFFEAF2FF)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: primary.withValues(alpha: 0.12),
                      blurRadius: 28,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: SvgPicture.asset(
                  'assets/images/logo.svg',
                  height: 76,
                ),
              ),
              const SizedBox(height: 22),
              Text(
                'MYTOEFL 2026',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: HexColor(mariner900),
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Ton formateur intelligent TOEFL iBT',
                style: TextStyle(
                  fontSize: 13.5,
                  color: HexColor(neutral60),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 28),
              MyToeflLoader(compact: true, size: 32, color: primary),
            ],
          ),
        ),
      ),
    );
  }
}
