import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/free_home_screen.dart';
import 'services/app_settings.dart';
import 'utils/app_theme.dart';

/// Strong VPN Free — نسخهٔ رایگان با کانفیگ‌های عمومی
/// صفحهٔ اصلی: فقط دکمهٔ اتصال و دکمهٔ بروزرسانی.
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppSettings.instance.load();

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF070D18),
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
  );

  runApp(const StrongVpnFreeApp());
}

class StrongVpnFreeApp extends StatelessWidget {
  const StrongVpnFreeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Strong VPN Free',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.dark,
      locale: const Locale('fa'),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final clamped =
            mq.textScaler.clamp(minScaleFactor: 0.85, maxScaleFactor: 1.20);
        return MediaQuery(
          data: mq.copyWith(textScaler: clamped),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const FreeHomeScreen(),
    );
  }
}
