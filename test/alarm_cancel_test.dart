import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prayer_alarm/models/prayer.dart';
import 'package:prayer_alarm/services/notification_service.dart';
import 'package:prayer_alarm/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Dismiss also cancels AlarmKit alarms (v1.0.4 bug)', () {
    test('dismiss on a notification removes the remaining AlarmKit '
        'UUIDs for that prayer today from the registry', () async {
      // خلل v1.0.4: زر "إغلاق" على إشعار كان يلغي الأرقام فقط،
      // فتبقى منبهات النظام (UUID) لنفس الصلاة ترنّ في الدقائق التالية.
      SharedPreferences.setMockInitialValues({});
      final now = DateTime.now();
      final todayKey =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final tomorrow = now.add(const Duration(days: 1));
      final tomorrowKey =
          '${tomorrow.year}-${tomorrow.month.toString().padLeft(2, '0')}-${tomorrow.day.toString().padLeft(2, '0')}';
      const uuidToday1 = '6b1f4c1e-0a7d-4f43-9a51-5d9f0c8e2a10';
      const uuidToday2 = '7c2f4c1e-0a7d-4f43-9a51-5d9f0c8e2a11';
      const uuidTomorrow = '8d3f4c1e-0a7d-4f43-9a51-5d9f0c8e2a12';
      final notifications = NotificationService();
      await notifications.writeRegistry([
        ScheduledAlarmRecord(
          id: uuidToday1,
          prayerKey: 'dhuhr',
          date: todayKey,
          alarmTime: now.add(const Duration(minutes: 2)),
        ),
        ScheduledAlarmRecord(
          id: uuidToday2,
          prayerKey: 'dhuhr',
          date: todayKey,
          alarmTime: now.add(const Duration(minutes: 3)),
        ),
        ScheduledAlarmRecord(
          id: '5',
          prayerKey: 'dhuhr',
          date: todayKey,
          alarmTime: now.add(const Duration(minutes: 4)),
        ),
        ScheduledAlarmRecord(
          id: uuidTomorrow,
          prayerKey: 'dhuhr',
          date: tomorrowKey,
          alarmTime: now.add(const Duration(days: 1)),
        ),
        ScheduledAlarmRecord(
          id: '9',
          prayerKey: 'asr',
          date: todayKey,
          alarmTime: now.add(const Duration(minutes: 2)),
        ),
      ]);
      final plugin = FlutterLocalNotificationsPlugin();
      final cancelled = await NotificationService.cancelRemainingWith(
        plugin,
        'alarm|dhuhr|5|$todayKey',
      );
      // منبهان نظام + إشعار واحد متبقٍ للظهر اليوم أُلغيت.
      expect(cancelled, 3);
      final remaining = await notifications.readRegistry();
      // الظهر غدًا والعصر اليوم فقط تبقى.
      expect(remaining.length, 2);
      expect(
        remaining.map((r) => r.id).toSet(),
        {uuidTomorrow, '9'},
      );
    });
  });

  group('Dismiss cancels remaining alarms of the same prayer, today only',
      () {
    /// سجل منبهات مجدولة لليوم وغدًا:
    /// - الظهر اليوم: منبه ماضٍ (11:50) + 3 قادمة (11:55، 11:56، 11:57).
    /// - الظهر غدًا: 3 منبهات (11:55، 11:56، 11:57).
    /// - العصر اليوم: منبهان قادمان (15:10، 15:11).
    List<ScheduledAlarmRecord> registry() => [
          ScheduledAlarmRecord(
            id: '1',
            prayerKey: 'dhuhr',
            date: '2026-12-06',
            alarmTime: DateTime(2026, 12, 6, 11, 50),
          ),
          ScheduledAlarmRecord(
            id: '2',
            prayerKey: 'dhuhr',
            date: '2026-12-06',
            alarmTime: DateTime(2026, 12, 6, 11, 55),
          ),
          ScheduledAlarmRecord(
            id: '3',
            prayerKey: 'dhuhr',
            date: '2026-12-06',
            alarmTime: DateTime(2026, 12, 6, 11, 56),
          ),
          ScheduledAlarmRecord(
            id: '4',
            prayerKey: 'dhuhr',
            date: '2026-12-06',
            alarmTime: DateTime(2026, 12, 6, 11, 57),
          ),
          ScheduledAlarmRecord(
            id: '5',
            prayerKey: 'dhuhr',
            date: '2026-12-07',
            alarmTime: DateTime(2026, 12, 7, 11, 55),
          ),
          ScheduledAlarmRecord(
            id: '6',
            prayerKey: 'dhuhr',
            date: '2026-12-07',
            alarmTime: DateTime(2026, 12, 7, 11, 56),
          ),
          ScheduledAlarmRecord(
            id: '7',
            prayerKey: 'dhuhr',
            date: '2026-12-07',
            alarmTime: DateTime(2026, 12, 7, 11, 57),
          ),
          ScheduledAlarmRecord(
            id: '8',
            prayerKey: 'asr',
            date: '2026-12-06',
            alarmTime: DateTime(2026, 12, 6, 15, 10),
          ),
          ScheduledAlarmRecord(
            id: '9',
            prayerKey: 'asr',
            date: '2026-12-06',
            alarmTime: DateTime(2026, 12, 6, 15, 11),
          ),
        ];

    test(
        'stop on a Dhuhr alarm cancels Dhuhr remaining today only — '
        'tomorrow Dhuhr and other prayers untouched', () {
      // المستخدم ضغط "إغلاق" على منبه الظهر الذي رنّ 11:54.
      final ids = NotificationService.idsToCancelForDismiss(
        registry: registry(),
        prayerKey: 'dhuhr',
        date: '2026-12-06',
        now: DateTime(2026, 12, 6, 11, 54),
      );
      // منبهات الظهر المتبقية اليوم فقط (2، 3، 4).
      expect(ids, ['2', '3', '4']);
      // منبه الظهر الماضي اليوم (1) لا يُلغى (حان وقته أصلًا).
      expect(ids, isNot(contains('1')));
      // منبهات الظهر غدًا (5، 6، 7) تبقى مجدولة.
      expect(ids, isNot(contains('5')));
      expect(ids, isNot(contains('6')));
      expect(ids, isNot(contains('7')));
      // منبهات العصر اليوم (8، 9) لا تُمسّ.
      expect(ids, isNot(contains('8')));
      expect(ids, isNot(contains('9')));
    });

    test('stop on an Asr alarm cancels only Asr remaining today', () {
      final ids = NotificationService.idsToCancelForDismiss(
        registry: registry(),
        prayerKey: 'asr',
        date: '2026-12-06',
        now: DateTime(2026, 12, 6, 15, 9),
      );
      expect(ids, ['8', '9']);
    });

    test('no remaining alarms for the prayer returns an empty list', () {
      final ids = NotificationService.idsToCancelForDismiss(
        registry: registry(),
        prayerKey: 'fajr',
        date: '2026-12-06',
        now: DateTime(2026, 12, 6, 11, 54),
      );
      expect(ids, isEmpty);
    });

    test('alarms already fired are not cancelled', () {
      // بعد انتهاء كل منبهات الظهر اليوم لا يبقى ما يُلغى.
      final ids = NotificationService.idsToCancelForDismiss(
        registry: registry(),
        prayerKey: 'dhuhr',
        date: '2026-12-06',
        now: DateTime(2026, 12, 6, 12, 5),
      );
      expect(ids, isEmpty);
    });

    test('registry records survive a JSON round-trip', () {
      final record = ScheduledAlarmRecord(
        id: '42',
        prayerKey: 'maghrib',
        date: '2026-12-06',
        alarmTime: DateTime(2026, 12, 6, 17, 20),
      );
      final restored = ScheduledAlarmRecord.fromJson(record.toJson());
      expect(restored.id, '42');
      expect(restored.prayerKey, 'maghrib');
      expect(restored.date, '2026-12-06');
      expect(restored.alarmTime, DateTime(2026, 12, 6, 17, 20));
    });

    test('registry records with AlarmKit UUID ids survive a round-trip',
        () {
      const uuid = '6b1f4c1e-0a7d-4f43-9a51-5d9f0c8e2a10';
      final record = ScheduledAlarmRecord(
        id: uuid,
        prayerKey: 'dhuhr',
        date: '2026-12-06',
        alarmTime: DateTime(2026, 12, 6, 11, 55),
      );
      final restored = ScheduledAlarmRecord.fromJson(record.toJson());
      expect(restored.id, uuid);
      expect(restored.prayerKey, 'dhuhr');
    });

    test('legacy integer ids from v1.0.3 registries are read as strings',
        () {
      final restored = ScheduledAlarmRecord.fromJson({
        'id': 7,
        'prayerKey': 'asr',
        'date': '2026-12-06',
        'alarmTime': DateTime(2026, 12, 6, 15, 10).toIso8601String(),
      });
      expect(restored.id, '7');
    });
  });

  group('Max alarms per prayer is 20', () {    test('alarmTimesFor generates up to 20 alarms', () {
      final prayerTime = DateTime(2026, 12, 6, 12, 0);
      final times = AlarmLogic.alarmTimesFor(prayerTime, 20);
      expect(times.length, 20);
      expect(times.first, DateTime(2026, 12, 6, 11, 40));
      expect(times.last, DateTime(2026, 12, 6, 11, 59));
    });

    test('alarmTimesFor clamps counts above 20', () {
      final prayerTime = DateTime(2026, 12, 6, 12, 0);
      expect(AlarmLogic.alarmTimesFor(prayerTime, 25).length, 20);
      expect(AlarmLogic.alarmTimesFor(prayerTime, 100).length, 20);
    });

    test('alarmTimesFor clamps counts below 1 to a single alarm', () {
      final prayerTime = DateTime(2026, 12, 6, 12, 0);
      final times = AlarmLogic.alarmTimesFor(prayerTime, 0);
      expect(times.length, 1);
      expect(times.single, DateTime(2026, 12, 6, 11, 59));
    });

    test('SettingsService.clampCount bounds are 1 and 20', () {
      expect(SettingsService.clampCount(0), 1);
      expect(SettingsService.clampCount(1), 1);
      expect(SettingsService.clampCount(5), 5);
      expect(SettingsService.clampCount(20), 20);
      expect(SettingsService.clampCount(21), 20);
      expect(SettingsService.clampCount(100), 20);
    });

    test('max alarms per prayer constant is 20, default stays 5', () {
      expect(AlarmLogic.maxAlarmsPerPrayer, 20);
      expect(AlarmLogic.minAlarmsPerPrayer, 1);
      // 5 صلوات × 20 منبهًا = 100، أي أكثر من حد iOS (64) — لذلك
      // تُجدول منبهات اليوم أولًا ثم الغد بما يتبقى (انظر
      // NotificationService.scheduleAlarms).
      expect(
        Prayer.values.length * AlarmLogic.maxAlarmsPerPrayer,
        greaterThan(NotificationService.maxPending),
      );
    });
  });
}
