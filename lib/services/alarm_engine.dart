import 'package:alarm_kit/alarm_kit.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../models/prayer.dart';
import 'notification_service.dart';
import 'settings_service.dart';

/// حالة إذن المنبهات الموحّدة — منبه نظام AlarmKit على iOS 26+،
/// وإلا إذن الإشعارات للمسار الاحتياطي (iOS أقدم من 26).
enum AlarmPermissionStatus {
  /// مسموح — المنبهات سترنّ.
  granted,

  /// مرفوض من إعدادات iOS — لا يمكن طلب الإذن مرة أخرى من داخل
  /// التطبيق؛ الحل الوحيد أن يفعّله المستخدم من إعدادات الآيفون.
  denied,

  /// الإشعارات مسموحة لكن صوتها مغلق — المنبهات ستظهر كبانر صامت
  /// بدون صوت (مسار الإشعارات فقط؛ منبهات النظام لا تعرف هذه
  /// الحالة لأنها تخترق إعدادات الصوت أصلًا).
  soundOff,

  /// لم يُطلب الإذن بعد أبدًا — يمكن عرض شرح ثم طلب الإذن.
  notDetermined,
}

class EnginePermissionStatus {
  const EnginePermissionStatus({
    required this.status,
    required this.viaAlarmKit,
  });

  final AlarmPermissionStatus status;

  /// true = الحالة من إذن منبهات النظام (AlarmKit)،
  /// false = من إذن الإشعارات (المسار الاحتياطي).
  final bool viaAlarmKit;
}

/// محرك المنبهات — يختار المسار حسب الجهاز:
///
/// - iOS 26+‎: منبهات نظام حقيقية (AlarmKit) — شاشة قفل كاملة
///   بزري "إيقاف" و"غفوة"، ترنّ حتى والهاتف على الوضع الصامت أو
///   في وضع التركيز، بدون حدّ 64 منبهًا.
/// - iOS أقدم: إشعارات محلية مجدولة بصوت (المسار الاحتياطي في
///   [NotificationService]).
///
/// السجل الموحّد (SharedPreferences) يحفظ كل المنبهات المجدولة
/// بمعرّفات نصية: UUID لمنبهات النظام، وأرقام كنصوص للإشعارات.
/// ضغط "إيقاف" على منبه نظام يلغي باقي منبهات نفس الصلاة في نفس
/// اليوم عبر StopPrayerAlarmsIntent في Swift؛ وضغطه على إشعار
/// يلغيها عبر معالج الإشعارات في [NotificationService].
/// الأزرار الثلاثة عند رنين منبه (موافقة يوسف 2026-12-10):
/// - "غفوة": يغفو المنبه ويرنّ بعد مدة الغفوة، والباقي كما هو.
/// - "إيقاف": يوقف المنبه ويلغي باقي منبهات نفس الصلاة في نفس اليوم.
/// - "استمرار": يلغي المنبه الذي يرنّ فقط، والباقي يكمل في مواعيده.
class AlarmEngine {
  AlarmEngine({
    required this.notifications,
    AlarmKit? kit,
    Uuid? uuid,
  }) : _kit = kit ?? AlarmKit.instance,
       _uuid = uuid ?? const Uuid();

  final NotificationService notifications;
  final AlarmKit _kit;
  final Uuid _uuid;

  bool? _alarmKitAvailable;

  static const Color tint = Color(0xFF0B6B4F);

  /// مفتاح intent "إيقاف" لمنبه — بصيغة stop:<prayerKey>:<date>،
  /// يفكّكه AppDelegate في Swift لينشئ StopPrayerAlarmsIntent.
  static String stopIntentKey(String prayerKey, String date) =>
      'stop:$prayerKey:$date';

  /// معرّف حتمي (UUID v5) لمنبه: نفس الصلاة واليوم والوقت يعطيان
  /// نفس المعرّف دائمًا، فإعادة الجدولة تستبدل المنبه بدل تكراره.
  String alarmIdFor(String prayerKey, String date, DateTime alarmTime) =>
      _uuid.v5(
        Namespace.url.value,
        'prayer-alarm:$prayerKey:$date:${alarmTime.toIso8601String()}',
      );

  /// معرّفات AlarmKit UUID (فيها شرطات)؛ معرّفات الإشعارات أرقام.
  static bool isAlarmKitId(String id) => id.contains('-');

  /// هل يدعم هذا الجهاز منبهات النظام (iOS 26+)؟
  Future<bool> get isAlarmKitAvailable async {
    final known = _alarmKitAvailable;
    if (known != null) return known;
    try {
      return _alarmKitAvailable = await _kit.isSupported();
    } catch (_) {
      return _alarmKitAvailable = false;
    }
  }

  /// فحص حالة إذن المنبهات الحالية (بدون عرض أي طلب).
  Future<EnginePermissionStatus> checkPermissionStatus() async {
    if (await isAlarmKitAvailable) {
      final state = await _kit.authorizationState();
      return EnginePermissionStatus(
        status: switch (state) {
          AlarmAuthorization.authorized => AlarmPermissionStatus.granted,
          AlarmAuthorization.denied => AlarmPermissionStatus.denied,
          AlarmAuthorization.notDetermined =>
              AlarmPermissionStatus.notDetermined,
        },
        viaAlarmKit: true,
      );
    }
    final status = await notifications.checkPermissionStatus();
    return EnginePermissionStatus(
      status: switch (status) {
        NotificationPermissionStatus.granted => AlarmPermissionStatus.granted,
        NotificationPermissionStatus.denied => AlarmPermissionStatus.denied,
        NotificationPermissionStatus.soundOff =>
            AlarmPermissionStatus.soundOff,
        NotificationPermissionStatus.notDetermined =>
            AlarmPermissionStatus.notDetermined,
      },
      viaAlarmKit: false,
    );
  }

  /// طلب إذن المنبهات من المستخدم — يعرض طلب النظام مرة واحدة
  /// فقط؛ إن كان مرفوضًا من قبل فلن يظهر شيء ويرجع false.
  Future<bool> requestPermissions() async {
    if (await isAlarmKitAvailable) {
      final state = await _kit.requestAuthorization();
      return state == AlarmAuthorization.authorized;
    }
    return notifications.requestPermissions();
  }

  /// فتح صفحة إعدادات التطبيق في إعدادات iOS حتى يفعّل المستخدم
  /// المنبهات يدويًا.
  Future<bool> openAppSettings() => notifications.openAppSettings();

  /// جدولة كل منبهات [days] المفعّلة حسب [settings].
  /// على مسار النظام لا حدّ 64 منبهًا، فتُجدول منبهات اليوم والغد
  /// كلها؛ وإن وصل النظام لحدّه الأقصى غير المعلن لمنبه ما، يُجدول
  /// ذلك المنبه كإشعار احتياطي بدل إسقاطه.
  ///
  /// تنظيف كامل أولًا (إصلاح تكرار v1.0.4): تُلغى كل منبهات النظام
  /// وكل الإشعارات قبل الجدولة من أي مسار، فلا يبقى منبه يتيم من
  /// جدولة سابقة أو من تبديل مسار (مثل ترقية v1.0.3 ← v1.0.4) ليظهر
  /// مع المنبه الجديد في نفس الدقيقة — منبه واحد لكل دقيقة فقط.
  Future<ScheduleResult> scheduleAlarms(
    List<PrayerDay> days,
    SettingsService settings,
  ) async {
    await _cancelEverything();
    if (await isAlarmKitAvailable) {
      final auth = await _kit.authorizationState();
      if (auth == AlarmAuthorization.authorized) {
        return _scheduleViaAlarmKit(days, settings);
      }
    }
    return notifications.scheduleAlarms(days, settings);
  }

  /// إلغاء كل شيء مجدول على المسارين: كل منبهات النظام الموجودة
  /// فعلًا في النظام (حتى اليتيمة غير المسجلة) + كل الإشعارات +
  /// السجل. تُتجاهل الأخطاء الفردية بهدوء.
  Future<void> _cancelEverything() async {
    if (await isAlarmKitAvailable) {
      try {
        final alarms = await _kit.alarms();
        for (final alarm in alarms) {
          try {
            await _kit.cancel(alarm.id);
          } catch (_) {}
        }
      } catch (_) {}
    }
    await notifications.cancelAll();
  }

  Future<ScheduleResult> _scheduleViaAlarmKit(
    List<PrayerDay> days,
    SettingsService settings,
  ) async {
    final now = DateTime.now();
    final todayKey = _dateKey(now);
    final registry = <ScheduledAlarmRecord>[];
    var scheduledToday = 0;
    var scheduledTomorrow = 0;
    // معرّفات الإشعارات البديلة تبدأ من 900000 حتى لا تتصادم مع
    // معرّفات جدولة الإشعارات العادية (1..).
    var fallbackNotificationId = 900000;
    for (final day in days) {
      final isToday = _dateKey(day.date) == todayKey;
      for (final prayer in Prayer.values) {
        if (!settings.enabled[prayer]!) continue;
        final prayerTime = day.times[prayer]!;
        for (final alarmTime in AlarmLogic.alarmTimesFor(
          prayerTime,
          settings.counts[prayer]!,
        )) {
          if (!alarmTime.isAfter(now.add(const Duration(seconds: 30)))) {
            continue;
          }
          final dateKey = _dateKey(day.date);
          final id = alarmIdFor(prayer.key, dateKey, alarmTime);
          try {
            await _scheduleAlarmKitAlarm(
              id: id,
              alertTitle: '${prayer.englishName} Prayer',
              countdownTitle: 'Snooze — ${prayer.englishName} Prayer',
              prayerKey: prayer.key,
              alarmTime: alarmTime,
              dateKey: dateKey,
              settings: settings,
            );
            registry.add(
              ScheduledAlarmRecord(
                id: id,
                prayerKey: prayer.key,
                date: dateKey,
                alarmTime: alarmTime,
              ),
            );
          } on AlarmKitException catch (e) {
            if (e.code == AlarmKitErrorCode.maximumLimitReached) {
              // حدّ النظام للمنبهات — بديل بإشعار واحد لهذا المنبه.
              final fallbackId = '${fallbackNotificationId++}';
              final record = await notifications.scheduleSingleAlarm(
                id: fallbackId,
                prayer: prayer,
                prayerTime: prayerTime,
                alarmTime: alarmTime,
                dayDate: day.date,
                settings: settings,
              );
              registry.add(record);
            } else {
              rethrow;
            }
          }
          // كتابة تدريجية للسجل بعد كل منبه: إن انقطعت الجدولة في
          // المنتصف (مثلًا تعطل التطبيق) لا يبقى منبه مجدول في
          // النظام خارج السجل، فيتعذر إلغاؤه لاحقًا بزر "إيقاف".
          await notifications.writeRegistry(registry);
          if (isToday) {
            scheduledToday++;
          } else {
            scheduledTomorrow++;
          }
        }
      }
    }
    return ScheduleResult(
      scheduledToday: scheduledToday,
      scheduledTomorrow: scheduledTomorrow,
      droppedToday: 0,
    );
  }

  /// جدولة منبه نظام واحد في وقت ثابت، بزرّي "إيقاف" و"غفوة"
  /// (الغفوة بمدة المستخدم)، والصوت المختار. زرّ "استمرار" الثالث
  /// لا يوجد له مكان في تنبيه AlarmKit نفسه (النظام يرسم زرّين
  /// فقط: إيقاف + ثانوي)، فيظهر في الإشعار الاحتياطي وشاشة الرنين
  /// داخل التطبيق وLive Activity فقط.
  /// إن رفض النظام اسم الصوت المخصص، تُعاد الجدولة بالصوت
  /// الافتراضي بدل فشل المنبه كله.
  Future<void> _scheduleAlarmKitAlarm({
    required String id,
    required String alertTitle,
    required String countdownTitle,
    required String prayerKey,
    required DateTime alarmTime,
    required String dateKey,
    required SettingsService settings,
  }) async {
    final sound = SettingsService.alarmKitSoundName(settings.sound);
    final presentation = AlarmPresentation(
      alert: AlarmAlert(
        title: alertTitle,
        stopButton: const AlarmButton(
          text: 'إيقاف',
          systemImageName: 'stop.fill',
        ),
        secondaryButton: const AlarmButton(
          text: 'غفوة',
          systemImageName: 'bell.slash',
        ),
        secondaryBehavior: AlarmSecondaryBehavior.countdown,
      ),
      countdown: AlarmCountdown(title: countdownTitle),
      paused: const AlarmPaused(
        title: 'Paused',
        resumeButton: AlarmButton(
          text: 'Resume',
          systemImageName: 'play.fill',
        ),
      ),
    );
    Future<void> schedule(String? soundName) => _kit.scheduleAlarm(
          id: id,
          schedule: AlarmSchedule.fixed(alarmTime),
          presentation: presentation,
          tint: tint,
          metadataKind: prayerKey,
          stopIntent: stopIntentKey(prayerKey, dateKey),
          sound: soundName,
          postAlert: Duration(minutes: settings.snoozeMinutes),
        );
    try {
      await schedule(sound);
    } on AlarmKitException catch (e) {
      if (sound != null && e.code == AlarmKitErrorCode.failed) {
        await schedule(null);
      } else {
        rethrow;
      }
    }
  }

  /// إلغاء كل المنبهات المجدولة لصلاة معيّنة (اليوم وغدًا) — يُستدعى
  /// فور إطفاء مفتاح الصلاة، حتى لا تصل منبهات صلاة أطفأها المستخدم.
  /// لا يمسّ الصلوات الأخرى، ولا يغيّر إعدادات الصلاة نفسها؛ إعادة
  /// تشغيل المفتاح تعيد جدولة منبهاتها. تعيد عدد المنبهات الملغاة.
  Future<int> cancelAllForPrayer(Prayer prayer) async {
    final registry = await notifications.readRegistry();
    final ids = NotificationService.idsToCancelForPrayerOff(
      registry: registry,
      prayerKey: prayer.key,
      now: DateTime.now(),
    );
    await _cancelIds(ids);
    if (ids.isNotEmpty) {
      await notifications.writeRegistry(
        NotificationService.registryAfterCancel(registry, ids),
      );
    }
    return ids.length;
  }

  /// إلغاء المنبهات المتبقية لصلاة معيّنة في يوم معيّن (ضغط
  /// "إيقاف" على منبه) — منبهات الغد والصلوات الأخرى لا تُمسّ.
  /// على مسار النظام يتولى ذلك intent "إيقاف" في Swift؛ هذه
  /// الدالة نفس المنطق من Dart (للمسار الاحتياطي وللاختبارات).
  /// تعيد عدد المنبهات الملغاة.
  Future<int> cancelRemainingForPrayerToday(
    Prayer prayer,
    String date,
  ) async {
    final registry = await notifications.readRegistry();
    final ids = NotificationService.idsToCancelForDismiss(
      registry: registry,
      prayerKey: prayer.key,
      date: date,
      now: DateTime.now(),
    );
    await _cancelIds(ids);
    if (ids.isNotEmpty) {
      await notifications.writeRegistry(
        NotificationService.registryAfterCancel(registry, ids),
      );
    }
    return ids.length;
  }

  /// إلغاء معرّفات عبر المسار الصحيح لكل منها: UUID لمنبهات
  /// النظام، وأرقام للإشعارات. المعرّفات غير الموجودة في النظام
  /// تُتجاهل بهدوء.
  Future<void> _cancelIds(List<String> ids) async {
    final available = await isAlarmKitAvailable;
    for (final id in ids) {
      if (isAlarmKitId(id) && available) {
        try {
          await _kit.cancel(id);
        } catch (_) {
          // منبه لم يعد موجودًا في النظام — لا مشكلة.
        }
      }
    }
    await notifications.cancelNotificationIds(ids);
  }

  /// جدولة منبه تجريبي حقيقي بعد [delay] (افتراضي 5 ثوانٍ) بالصوت
  /// المختار وزرّي غفوة/إيقاف — للتحقق أن المنبهات ترن فعلًا.
  /// على مسار النظام: منبه نظام حقيقي بشاشة القفل الكاملة.
  Future<void> scheduleTestAlarm(
    SettingsService settings, {
    Duration delay = const Duration(seconds: 5),
  }) async {
    final now = DateTime.now();
    final at = now.add(delay);
    final dateKey = _dateKey(now);
    // ألغِ أي منبه تجريبي سابق أولًا.
    final registry = await notifications.readRegistry();
    final oldTest = registry.where((r) => r.prayerKey == 'test').toList();
    await _cancelIds(oldTest.map((r) => r.id).toList());
    final kept = registry.where((r) => r.prayerKey != 'test').toList();

    if (await isAlarmKitAvailable) {
      final auth = await _kit.authorizationState();
      if (auth == AlarmAuthorization.authorized) {
        final id = _uuid.v4();
        await _scheduleAlarmKitAlarm(
          id: id,
          alertTitle: 'Test Alarm',
          countdownTitle: 'Snooze — Test Alarm',
          prayerKey: 'test',
          alarmTime: at,
          dateKey: dateKey,
          settings: settings,
        );
        kept.add(
          ScheduledAlarmRecord(
            id: id,
            prayerKey: 'test',
            date: dateKey,
            alarmTime: at,
          ),
        );
        await notifications.writeRegistry(kept);
        return;
      }
    }
    await notifications.scheduleTestAlarm(settings, delay: delay);
  }

  /// بث تحديثات منبهات النظام — يتيح للواجهة عرض شاشة رنين داخل
  /// التطبيق عندما يرنّ منبه والتطبيق مفتوح (الحالة الوحيدة التي
  /// لا يعرض فيها iOS شاشة القفل الكاملة: الهاتف مفتوح ويُستخدم
  /// تطبيق آخر، فيظهر تنبيه النظام كبانر فقط).
  Stream<List<Alarm>> get alarmUpdates => _kit.alarmUpdates;

  /// سجل المنبه المجدول بمعرّفه (لمعرفة صلاته وتاريخه من شاشة الرنين).
  Future<ScheduledAlarmRecord?> recordForAlarmId(String id) async {
    final registry = await notifications.readRegistry();
    for (final record in registry) {
      if (record.id == id) return record;
    }
    return null;
  }

  /// إيقاف منبه يرنّ الآن + إلغاء باقي منبهات نفس الصلاة في نفس
  /// اليوم (زر "إيقاف" في شاشة الرنين داخل التطبيق).
  Future<void> stopRingingAlarm(String alarmId) async {
    try {
      await _kit.stop(alarmId);
    } catch (_) {}
    final record = await recordForAlarmId(alarmId);
    if (record == null) return;
    final prayer = _prayerForKey(record.prayerKey);
    if (prayer != null) {
      await cancelRemainingForPrayerToday(prayer, record.date);
    }
  }

  /// غفوة لمنبه يرنّ الآن (زر "غفوة" في شاشة الرنين داخل التطبيق).
  Future<void> snoozeRingingAlarm(String alarmId) async {
    try {
      await _kit.countdown(alarmId);
    } catch (_) {}
  }

  /// استمرار لمنبه يرنّ الآن (زر "استمرار" في شاشة الرنين داخل
  /// التطبيق): يلغي المنبه الذي يرنّ فقط، من غير إعادة رنين ومن
  /// غير إلغاء باقي منبهات نفس الصلاة في نفس اليوم — فهي تكمل
  /// في مواعيدها المجدولة عادي. عكس "إيقاف" الذي يلغي الباقي.
  Future<void> continueRingingAlarm(String alarmId) async {
    try {
      await _kit.stop(alarmId);
    } catch (_) {}
  }

  static Prayer? _prayerForKey(String key) {
    for (final prayer in Prayer.values) {
      if (prayer.key == key) return prayer;
    }
    return null; // 'test' مثلًا — ليس صلاة، لا باقي منبهات له.
  }

  static String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
