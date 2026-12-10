import 'package:alarm_kit/alarm_kit.dart';
import 'package:alarm_kit/src/messages.g.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prayer_alarm/models/prayer.dart';
import 'package:prayer_alarm/services/alarm_engine.dart';
import 'package:prayer_alarm/services/notification_service.dart';
import 'package:prayer_alarm/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// بديل مزيف لواجهة AlarmKit (Pigeon) — يسجّل الجدولة والإلغاء
/// ويتيح حقن أخطاء (حدّ أقصى، صوت مرفوض) لاختبار بدائل المحرك.
class FakeAlarmKitHostApi extends AlarmKitHostApi {
  FakeAlarmKitHostApi() : super();

  bool supported = true;
  AuthorizationMessage authState = AuthorizationMessage.authorized;
  final List<ConfigurationMessage> scheduled = [];
  final List<String> cancelled = [];

  /// ألقِ خطأ حدّ أقصى عند جدولة هذه المعرّفات.
  final Set<String> maxLimitIds = {};

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<AuthorizationMessage> authorizationState() async => authState;

  @override
  Future<AuthorizationMessage> requestAuthorization() async {
    authState = AuthorizationMessage.authorized;
    return authState;
  }

  @override
  Future<AlarmMessage> schedule(ConfigurationMessage configuration) async {
    if (maxLimitIds.contains(configuration.id)) {
      throw PlatformException(code: 'maximumLimitReached');
    }
    scheduled.add(configuration);
    return AlarmMessage(
      id: configuration.id,
      state: AlarmStateMessage.scheduled,
      preAlert: configuration.preAlert,
      postAlert: configuration.postAlert,
      schedule: configuration.schedule,
    );
  }

  @override
  Future<void> cancel(String id) async {
    cancelled.add(id);
  }

  /// المنبهات الموقوفة عبر stop (زر "استمرار" أو "إيقاف" في شاشة
  /// الرنين داخل التطبيق) — تختلف عن الملغاة (cancel).
  final List<String> stopped = [];

  @override
  Future<void> stop(String id) async {
    stopped.add(id);
  }

  @override
  Future<List<AlarmMessage>> alarms() async => [
        for (final c in scheduled)
          AlarmMessage(
            id: c.id,
            state: AlarmStateMessage.scheduled,
            schedule: c.schedule,
          ),
      ];
}

String _dateKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tzdata.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('Africa/Cairo'));

  late FakeAlarmKitHostApi fakeApi;
  late AlarmEngine engine;
  late NotificationService notifications;
  late SettingsService settings;
  late List<MethodCall> notificationCalls;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    // الاختبار يعمل على منصة افتراضية (أندرويد)؛ المنبهات فرع iOS
    // من الإضافة، فنجعل المنصة iOS ونسجّل تنفيذ iOS حتى تعمل
    // استدعاءات الإضافة (cancelAll / zonedSchedule / cancel)؛
    // الاستدعاءات نفسها تذهب لقناة MethodChannel المُحاكاة أدناه.
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    IOSFlutterLocalNotificationsPlugin.registerWith();
    fakeApi = FakeAlarmKitHostApi();
    notifications = NotificationService();
    engine = AlarmEngine(
      notifications: notifications,
      kit: AlarmKit(api: fakeApi, isIOS: true),
    );
    settings = SettingsService()
      ..sound = 'default'
      ..snoozeMinutes = 5;
    for (final p in Prayer.values) {
      settings.enabled[p] = false;
      settings.counts[p] = 5;
    }
    notificationCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (MethodCall call) async {
        notificationCalls.add(call);
        switch (call.method) {
          case 'initialize':
            return true;
          case 'pendingNotificationRequests':
            return <Map<String, Object?>>[];
          default:
            return null;
        }
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      null,
    );
    debugDefaultTargetPlatformOverride = null;
  });

  PrayerDay dayAt(DateTime base, {required int dhuhrOffsetHours}) {
    final date = DateTime(base.year, base.month, base.day);
    return PrayerDay(
      date: date,
      times: {
        Prayer.fajr: base.add(const Duration(hours: 1)),
        Prayer.dhuhr: base.add(Duration(hours: dhuhrOffsetHours)),
        Prayer.asr: base.add(Duration(hours: dhuhrOffsetHours + 2)),
        Prayer.maghrib: base.add(Duration(hours: dhuhrOffsetHours + 3)),
        Prayer.isha: base.add(Duration(hours: dhuhrOffsetHours + 4)),
      },
      hijriDate: '',
      source: 'test',
    );
  }

  group('AlarmKit is the primary path on iOS 26+', () {
    test('schedules pre-prayer alarms with fixed times, sound, '
        'snooze and stop key', () async {
      final now = DateTime.now();
      settings.enabled[Prayer.dhuhr] = true;
      settings.counts[Prayer.dhuhr] = 2;
      final result = await engine.scheduleAlarms([dayAt(now, dhuhrOffsetHours: 2)], settings);

      expect(result.scheduled, 2);
      expect(result.droppedToday, 0);
      expect(fakeApi.scheduled.length, 2);
      final dhuhr = now.add(const Duration(hours: 2));
      final expectedTimes = [
        dhuhr.subtract(const Duration(minutes: 2)),
        dhuhr.subtract(const Duration(minutes: 1)),
      ];
      for (var i = 0; i < 2; i++) {
        final config = fakeApi.scheduled[i];
        expect(
          config.id,
          engine.alarmIdFor('dhuhr', _dateKey(now), expectedTimes[i]),
        );
        expect(config.schedule?.fixedMillis,
            expectedTimes[i].millisecondsSinceEpoch);
        expect(config.sound, isNull); // الصوت الافتراضي للنظام فقط.
        expect(config.postAlert, 300.0);
        expect(config.stopIntent, 'stop:dhuhr:${_dateKey(now)}');
        expect(config.metadataKind, 'dhuhr');
        expect(config.presentation.alert.title, 'Dhuhr Prayer');
      }
      // السجل يحفظ المعرّفات نفسها.
      final registry = await notifications.readRegistry();
      expect(registry.length, 2);
      expect(
        registry.map((r) => r.id).toSet(),
        fakeApi.scheduled.map((c) => c.id).toSet(),
      );
    });

    test('re-scheduling the same alarms reuses the same ids', () async {
      final now = DateTime.now();
      settings.enabled[Prayer.dhuhr] = true;
      settings.counts[Prayer.dhuhr] = 2;
      final days = [dayAt(now, dhuhrOffsetHours: 2)];
      await engine.scheduleAlarms(days, settings);
      final firstIds = fakeApi.scheduled.map((c) => c.id).toList();
      await engine.scheduleAlarms(days, settings);
      final secondIds =
          fakeApi.scheduled.sublist(2).map((c) => c.id).toList();
      expect(secondIds, firstIds);
      // المنبهات القديمة أُلغيت قبل إعادة الجدولة.
      expect(fakeApi.cancelled, firstIds);
    });

    test('alarm ids are deterministic UUIDs', () {
      final t = DateTime(2026, 12, 6, 11, 55);
      final a = engine.alarmIdFor('dhuhr', '2026-12-06', t);
      final b = engine.alarmIdFor('dhuhr', '2026-12-06', t);
      expect(a, b);
      expect(
        a,
        matches(
          RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          ),
        ),
      );
      expect(
        engine.alarmIdFor('dhuhr', '2026-12-06', t.add(const Duration(minutes: 1))),
        isNot(a),
      );
      expect(
        engine.alarmIdFor('asr', '2026-12-06', t),
        isNot(a),
      );
    });

    test('stop intent key format matches the Swift parser', () {
      expect(
        AlarmEngine.stopIntentKey('dhuhr', '2026-12-06'),
        'stop:dhuhr:2026-12-06',
      );
    });

    test('scheduled alarms use the system default sound', () async {
      final now = DateTime.now();
      settings.enabled[Prayer.dhuhr] = true;
      settings.counts[Prayer.dhuhr] = 1;
      await engine.scheduleAlarms([dayAt(now, dhuhrOffsetHours: 2)], settings);
      expect(fakeApi.scheduled.length, 1);
      // null = صوت النظام الافتراضي؛ لا أصوات مخصصة منذ v1.0.5.
      expect(fakeApi.scheduled.single.sound, isNull);
    });

    test('maximum limit for one alarm falls back to a notification '
        'for it', () async {
      final now = DateTime.now();
      settings.enabled[Prayer.dhuhr] = true;
      settings.counts[Prayer.dhuhr] = 2;
      final dhuhr = now.add(const Duration(hours: 2));
      final firstId = engine.alarmIdFor(
        'dhuhr',
        _dateKey(now),
        dhuhr.subtract(const Duration(minutes: 2)),
      );
      fakeApi.maxLimitIds.add(firstId);
      await engine.scheduleAlarms([dayAt(now, dhuhrOffsetHours: 2)], settings);
      expect(fakeApi.scheduled.length, 1);
      expect(
        notificationCalls.where((c) => c.method == 'zonedSchedule').length,
        1,
      );
      final registry = await notifications.readRegistry();
      expect(registry.length, 2);
      expect(registry.map((r) => r.id), isNot(contains(firstId)));
      expect(
        registry.where((r) => AlarmEngine.isAlarmKitId(r.id)).length,
        1,
      );
      expect(
        registry.where((r) => !AlarmEngine.isAlarmKitId(r.id)).length,
        1,
      );
    });

    test('test alarm schedules a real AlarmKit alarm seconds ahead',
        () async {
      final before = DateTime.now();
      await engine.scheduleTestAlarm(settings);
      expect(fakeApi.scheduled.length, 1);
      final config = fakeApi.scheduled.single;
      final at = DateTime.fromMillisecondsSinceEpoch(
        config.schedule!.fixedMillis!,
      );
      expect(at.difference(before).inSeconds, inInclusiveRange(4, 6));
      expect(config.presentation.alert.title, 'Test Alarm');
      expect(config.sound, isNull); // الصوت الافتراضي للنظام فقط.
      expect(config.postAlert, 300.0);
      expect(config.stopIntent, 'stop:test:${_dateKey(before)}');
      final registry = await notifications.readRegistry();
      expect(registry.length, 1);
      expect(registry.single.prayerKey, 'test');
    });
  });

  group('Cancel rules on the AlarmKit path', () {
    Future<List<PrayerDay>> scheduleTwoDays() async {
      final now = DateTime.now();
      settings.enabled[Prayer.dhuhr] = true;
      settings.enabled[Prayer.asr] = true;
      settings.counts[Prayer.dhuhr] = 2;
      settings.counts[Prayer.asr] = 1;
      final days = [
        dayAt(now, dhuhrOffsetHours: 2),
        dayAt(now.add(const Duration(days: 1)), dhuhrOffsetHours: 2),
      ];
      await engine.scheduleAlarms(days, settings);
      return days;
    }

    test('cancelAllForPrayer cancels that prayer on all days only',
        () async {
      await scheduleTwoDays();
      expect(fakeApi.scheduled.length, 6);
      final dhuhrIds = fakeApi.scheduled
          .where((c) => c.metadataKind == 'dhuhr')
          .map((c) => c.id)
          .toList();
      final cancelled = await engine.cancelAllForPrayer(Prayer.dhuhr);
      expect(cancelled, 4);
      expect(fakeApi.cancelled.toSet(), dhuhrIds.toSet());
      final registry = await notifications.readRegistry();
      expect(registry.length, 2);
      expect(registry.every((r) => r.prayerKey == 'asr'), isTrue);
    });

    test('stop after the first pre-alarm cancels the remaining ones '
        'for that prayer today only (v1.0.4 bug)', () async {
      // سيناريو يوسف: العشاء 5 منبهات؛ الأول رنّ وضغط "إيقاف"،
      // فالباقي (بعد دقيقة وما بعدها) يجب ألا يرنّ — وغدًا تعود كلها،
      // والصلوات الأخرى لا تُمسّ.
      final now = DateTime.now();
      final todayKey = _dateKey(now);
      final tomorrowKey = _dateKey(now.add(const Duration(days: 1)));
      final ishaTime = now.add(const Duration(hours: 2));
      final ishaToday = List.generate(
        5,
        (i) => ishaTime.subtract(Duration(minutes: 5 - i)),
      );
      // الأول حان وقته (رنّ)، والـ 4 الباقية في المستقبل.
      final pastTime = now.subtract(const Duration(minutes: 1));
      final pastFirst = ScheduledAlarmRecord(
        id: engine.alarmIdFor('isha', todayKey, pastTime),
        prayerKey: 'isha',
        date: todayKey,
        alarmTime: pastTime,
      );
      final futureToday = ishaToday.sublist(1).map(
            (t) => ScheduledAlarmRecord(
              id: engine.alarmIdFor('isha', todayKey, t),
              prayerKey: 'isha',
              date: todayKey,
              alarmTime: t,
            ),
          );
      final tomorrow = List.generate(
        5,
        (i) => ScheduledAlarmRecord(
          id: engine.alarmIdFor(
            'isha',
            tomorrowKey,
            ishaTime.add(const Duration(days: 1)).subtract(Duration(minutes: 5 - i)),
          ),
          prayerKey: 'isha',
          date: tomorrowKey,
          alarmTime: ishaTime
              .add(const Duration(days: 1))
              .subtract(Duration(minutes: 5 - i)),
        ),
      );
      final dhuhrToday = [
        ScheduledAlarmRecord(
          id: engine.alarmIdFor(
            'dhuhr',
            todayKey,
            now.add(const Duration(hours: 1)),
          ),
          prayerKey: 'dhuhr',
          date: todayKey,
          alarmTime: now.add(const Duration(hours: 1)),
        ),
      ];
      await notifications.writeRegistry([
        pastFirst,
        ...futureToday,
        ...tomorrow,
        ...dhuhrToday,
      ]);
      final cancelled = await engine.cancelRemainingForPrayerToday(
        Prayer.isha,
        todayKey,
      );
      // الـ 4 المتبقية اليوم فقط أُلغيت.
      expect(cancelled, 4);
      expect(
        fakeApi.cancelled.toSet(),
        futureToday.map((r) => r.id).toSet(),
      );
      final registry = await notifications.readRegistry();
      // صفر منبهات متبقية للعشاء اليوم (الماضي وحده بقي كسجل منتهٍ).
      expect(
        registry
            .where((r) => r.prayerKey == 'isha' && r.date == todayKey)
            .length,
        1,
      );
      expect(
        registry
            .where(
              (r) =>
                  r.prayerKey == 'isha' &&
                  r.date == todayKey &&
                  r.alarmTime.isAfter(now),
            )
            .length,
        0,
      );
      // العشاء غدًا كاملة (5)، والظهر اليوم لم يُمسّ.
      expect(
        registry
            .where((r) => r.prayerKey == 'isha' && r.date == tomorrowKey)
            .length,
        5,
      );
      expect(
        registry.where((r) => r.prayerKey == 'dhuhr').length,
        1,
      );
    });
  });

  group('One alert per alarm minute (dedup, v1.0.5)', () {
    test('revoking AlarmKit authorization falls back to notifications '
        'without duplicates', () async {
      final now = DateTime.now();
      settings.enabled[Prayer.dhuhr] = true;
      settings.counts[Prayer.dhuhr] = 2;
      await engine.scheduleAlarms([dayAt(now, dhuhrOffsetHours: 2)], settings);
      expect(fakeApi.scheduled.length, 2);
      final kitIds = fakeApi.scheduled.map((c) => c.id).toList();
      // سحب إذن المنبهات: الجدولة التالية تتحول للإشعارات.
      fakeApi.authState = AuthorizationMessage.denied;
      notificationCalls.clear();
      await engine.scheduleAlarms([dayAt(now, dhuhrOffsetHours: 2)], settings);
      // منبهات النظام القديمة أُلغيت — لا ترنّ مع الإشعارات.
      expect(fakeApi.cancelled.toSet(), kitIds.toSet());
      expect(
        notificationCalls.where((c) => c.method == 'zonedSchedule').length,
        2,
      );
      final registry = await notifications.readRegistry();
      expect(registry.length, 2);
      expect(
        registry.every((r) => !AlarmEngine.isAlarmKitId(r.id)),
        isTrue,
      );
    });

    test('switching from notifications to AlarmKit cancels the '
        'notifications', () async {
      fakeApi.supported = false;
      final now = DateTime.now();
      settings.enabled[Prayer.dhuhr] = true;
      settings.counts[Prayer.dhuhr] = 2;
      await engine.scheduleAlarms([dayAt(now, dhuhrOffsetHours: 2)], settings);
      expect(
        notificationCalls.where((c) => c.method == 'zonedSchedule').length,
        2,
      );
      // الترقية لمسار النظام: الإشعارات القديمة يجب أن تُلغى.
      fakeApi.supported = true;
      engine = AlarmEngine(
        notifications: notifications,
        kit: AlarmKit(api: fakeApi, isIOS: true),
      );
      notificationCalls.clear();
      await engine.scheduleAlarms([dayAt(now, dhuhrOffsetHours: 2)], settings);
      expect(notificationCalls.any((c) => c.method == 'cancelAll'), isTrue);
      expect(fakeApi.scheduled.length, 2);
      final registry = await notifications.readRegistry();
      expect(registry.length, 2);
      expect(
        registry.every((r) => AlarmEngine.isAlarmKitId(r.id)),
        isTrue,
      );
    });
  });

  group('Notification fallback below iOS 26', () {
    test('schedules notifications when AlarmKit is unsupported',
        () async {
      fakeApi.supported = false;
      final now = DateTime.now();
      settings.enabled[Prayer.dhuhr] = true;
      settings.counts[Prayer.dhuhr] = 2;
      final result =
          await engine.scheduleAlarms([dayAt(now, dhuhrOffsetHours: 2)], settings);
      expect(result.scheduled, 2);
      expect(fakeApi.scheduled, isEmpty);
      expect(
        notificationCalls.where((c) => c.method == 'zonedSchedule').length,
        2,
      );
      final registry = await notifications.readRegistry();
      expect(registry.length, 2);
      expect(
        registry.every((r) => !AlarmEngine.isAlarmKitId(r.id)),
        isTrue,
      );
    });

    test('permission status falls back to notifications when '
        'AlarmKit is unsupported', () async {
      fakeApi.supported = false;
      final status = await engine.checkPermissionStatus();
      expect(status.viaAlarmKit, isFalse);
      // حالة جديدة لم يُطلب فيها الإذن أبدًا — "لم يُطلب بعد".
      expect(status.status, AlarmPermissionStatus.notDetermined);
    });

    test('permission status reports AlarmKit authorization when '
        'supported', () async {
      fakeApi.authState = AuthorizationMessage.denied;
      var status = await engine.checkPermissionStatus();
      expect(status.viaAlarmKit, isTrue);
      expect(status.status, AlarmPermissionStatus.denied);
      fakeApi.authState = AuthorizationMessage.notDetermined;
      status = await engine.checkPermissionStatus();
      expect(status.status, AlarmPermissionStatus.notDetermined);
    });
  });

  group('Three ringing buttons (v1.0.7)', () {
    test('scheduled alarms show Arabic stop/snooze labels', () async {
      final now = DateTime.now();
      settings.enabled[Prayer.dhuhr] = true;
      settings.counts[Prayer.dhuhr] = 1;
      await engine.scheduleAlarms(
        [dayAt(now, dhuhrOffsetHours: 2)],
        settings,
      );
      expect(fakeApi.scheduled.length, 1);
      final alert = fakeApi.scheduled.single.presentation.alert;
      expect(alert.stopButton.text, 'إيقاف');
      expect(alert.secondaryButton?.text, 'غفوة');
    });

    test('continue stops only the ringing alarm and keeps the rest',
        () async {
      final now = DateTime.now();
      settings.enabled[Prayer.dhuhr] = true;
      settings.counts[Prayer.dhuhr] = 2;
      await engine.scheduleAlarms(
        [dayAt(now, dhuhrOffsetHours: 2)],
        settings,
      );
      expect(fakeApi.scheduled.length, 2);
      final ringingId = fakeApi.scheduled.first.id;
      await engine.continueRingingAlarm(ringingId);
      expect(fakeApi.stopped, [ringingId]);
      expect(fakeApi.cancelled, isEmpty);
      // السجل كما هو: باقي المنبهات تبقى مجدولة.
      final registry = await notifications.readRegistry();
      expect(registry.length, 2);
    });

    test('notification Continue action leaves the registry untouched',
        () async {
      final now = DateTime.now();
      final todayKey = _dateKey(now);
      final records = [
        ScheduledAlarmRecord(
          id: engine.alarmIdFor(
            'dhuhr',
            todayKey,
            now.add(const Duration(hours: 2)),
          ),
          prayerKey: 'dhuhr',
          date: todayKey,
          alarmTime: now.add(const Duration(hours: 2)),
        ),
        ScheduledAlarmRecord(
          id: engine.alarmIdFor(
            'dhuhr',
            todayKey,
            now.add(const Duration(hours: 2, minutes: 1)),
          ),
          prayerKey: 'dhuhr',
          date: todayKey,
          alarmTime: now.add(const Duration(hours: 2, minutes: 1)),
        ),
      ];
      await notifications.writeRegistry(records);
      await notifications.handleForegroundAction(
        NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          id: 1,
          actionId: NotificationService.actionContinue,
          payload: 'alarm|dhuhr|5|$todayKey',
        ),
      );
      final registry = await notifications.readRegistry();
      expect(registry.length, 2);
      expect(
        registry.map((r) => r.id).toSet(),
        records.map((r) => r.id).toSet(),
      );
    });
  });
}
