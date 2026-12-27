import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:toefl/remote/local/shared_pref/localization_shared_pref.dart';
import 'package:toefl/routes/navigator_key.dart';
import 'package:toefl/routes/route_key.dart';
import 'package:toefl/routes/route_observer.dart';
import 'package:toefl/routes/routes.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/utils/local_notification.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:toefl/utils/locale.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  requestNotificationPermission();
  await NotificationHelper.ensureInitialized();
  await EasyLocalization.ensureInitialized();

  final selectedLocale = await LocalizationSharedPreference().getSelectedLang();

  runApp(
    EasyLocalization(
      supportedLocales: [
        Locale(LocaleEnum.id.name),
        Locale(LocaleEnum.en.name),
      ],
      path: 'assets/translation',
      fallbackLocale: Locale(LocaleEnum.en.name),
      startLocale: selectedLocale != null
          ? Locale(selectedLocale)
          : Locale(LocaleEnum.en.name),
      child: const ProviderScope(child: MyApp()),
    ),
  );
}

void requestNotificationPermission() async {
  var status = await Permission.notification.status;
  if (!status.isGranted) {
    await Permission.notification.request();
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final seedPrimary = HexColor(mariner700);
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedPrimary,
      primary: seedPrimary,
      surface: Colors.white,
    ).copyWith(outline: HexColor(mariner800));

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: context.localizationDelegates,
      supportedLocales: context.supportedLocales,
      locale: context.locale,
      title: 'MYTOEFL 2026',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        scaffoldBackgroundColor: Colors.white,
        primaryColor: seedPrimary,
        secondaryHeaderColor: HexColor(mariner100),
        fontFamily: GoogleFonts.nunito().fontFamily,
        appBarTheme: AppBarTheme(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0.5,
          foregroundColor: HexColor(neutral90),
          centerTitle: false,
          titleTextStyle: GoogleFonts.nunito(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: HexColor(neutral90),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        chipTheme: ChipThemeData(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          side: BorderSide(color: HexColor(neutral40)),
        ),
      ),
      initialRoute: RouteKey.root,
      routes: routes,
      navigatorKey: navigatorKey,
      navigatorObservers: [
        NavigatorHistory(),
      ],
    );
  }
}
