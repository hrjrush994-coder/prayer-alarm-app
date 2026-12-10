import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'screens/home_screen.dart';
import 'services/notification_service.dart';

const _green = Color(0xFF0B6B4F);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // القاهرة — التوقيت المحلي للمنبهات (نفس توقيت مصر كلها،
  // والمنصورة في نفس المنطقة الزمنية).
  tzdata.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('Africa/Cairo'));

  // التاريخ الهجري بالعربية.
  HijriCalendar.setLocal('en');

  // الإشعارات + معالجة الأزرار الثلاثة أثناء فتح التطبيق.
  // (معالج الإيقاف يلغي المنبهات المتبقية لنفس الصلاة في نفس اليوم
  // فقط؛ ومعالج الغفوة يجدول تذكيرًا واحدًا؛ ومعالج الاستمرار
  // يلغي المنبه الذي يرنّ فقط ويترك الباقي في مواعيده.)
  final notifications = NotificationService();
  await notifications.init(
    onForegroundAction: notifications.handleForegroundAction,
  );

  runApp(const PrayerAlarmApp());
}

class PrayerAlarmApp extends StatelessWidget {
  const PrayerAlarmApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Prayer Alarm',
      debugShowCheckedModeBanner: false,
      locale: const Locale('en'),
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _green,
          primary: _green,
          secondary: const Color(0xFFC9A227),
        ),
        scaffoldBackgroundColor: const Color(0xFFF7F3E8),
        appBarTheme: const AppBarTheme(
          backgroundColor: _green,
          foregroundColor: Colors.white,
          centerTitle: true,
        ),
      ),
      home: const HomeScreen(),
    );
  }
}
