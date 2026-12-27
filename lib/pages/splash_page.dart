import 'package:flutter/material.dart';
import 'package:flutter_svg/svg.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/remote/env.dart';
import 'package:toefl/remote/local/shared_pref/auth_shared_preferences.dart';
import 'package:toefl/remote/local/shared_pref/onboarding_shared_preferences.dart';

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
    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgPicture.asset(
              'assets/images/logo.svg',
              height: 88,
            ),
            const SizedBox(height: 16),
            const Text(
              'MYTOEFL 2026',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: Color(0xFF2E4C7A),
                letterSpacing: 0.6,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Ton formateur personnel TOEFL iBT',
              style: TextStyle(
                fontSize: 13,
                color: Color(0xFF888888),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
