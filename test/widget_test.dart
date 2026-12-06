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
        i < 20 && find.text('ظبط منبهات النهاردة').evaluate().isEmpty;
        i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('منبه الصلاة'), findsWidgets);
    // بعد العشاء تكون الصلاة القادمة فجر الغد فيتغير العنوان.
    expect(
      find.text('الصلاة القادمة').evaluate().length +
          find.text('الصلاة القادمة (غدًا)').evaluate().length,
      1,
    );
    expect(find.text('ظبط منبهات النهاردة'), findsOneWidget);
    expect(find.text('الفجر'), findsWidgets);
    expect(find.text('الظهر'), findsWidgets);
    expect(find.text('العصر'), findsWidgets);
    expect(find.text('المغرب'), findsWidgets);
    expect(find.text('العشاء'), findsWidgets);
  });
}
