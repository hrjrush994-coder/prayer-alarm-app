import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:prayer_alarm/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Home screen shows next prayer, prayers list and schedule button',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    // شاشة طويلة حتى تظهر كل العناصر دون تمرير (ListView يبني الظاهر فقط).
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const PrayerAlarmApp());
    // انتظر تحميل المواقيت (الحساب المحلي يعمل بدون شبكة في الاختبار).
    // لا نستخدم pumpAndSettle لأن عدّاد الثانية يجعل الإطارات مستمرة.
    for (var i = 0;
        i < 20 && find.text("Set Today's Alarms").evaluate().isEmpty;
        i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('Prayer Alarm'), findsWidgets);
    // بعد العشاء تكون الصلاة القادمة فجر الغد فيتغير العنوان.
    expect(
      find.text('Next Prayer').evaluate().length +
          find.text('Next Prayer (tomorrow)').evaluate().length,
      1,
    );
    expect(find.text("Set Today's Alarms"), findsOneWidget);
    expect(find.text('Fajr'), findsWidgets);
    expect(find.text('Dhuhr'), findsWidgets);
    expect(find.text('Asr'), findsWidgets);
    expect(find.text('Maghrib'), findsWidgets);
    expect(find.text('Isha'), findsWidgets);
  });
}
