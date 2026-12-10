import 'dart:convert';

import 'package:alarm_kit/alarm_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/prayer.dart';
import 'settings_service.dart';

/// حالة إذن الإشعارات في iOS.
enum NotificationPermissionStatus {
  /// مسموح بالإشعارات وصوتها — المنبهات سترنّ.
  granted,

  /// مرفوض من إعدادات iOS — لا يمكن طلب الإذن مرة أخرى من داخل
  /// التطبيق؛ الحل الوحيد أن يفعّلها المستخدم من إعدادات الآيفون.
  denied,

  /// مسموح بالإشعارات لكن صوتها مغلق من إعدادات iOS — المنبهات
  /// ستظهر كبانر صامت بدون صوت (هذا ما كان يحدث: البانر يصل
  /// والرنين لا يُسمع).
  soundOff,

  /// لم يُطلب الإذن بعد أبدًا — يمكن عرض شرح ثم طلب الإذن.
  notDetermined,
}

/// نتيجة جدولة المنبهات.
class ScheduleResult {
  const ScheduleResult({
    required this.scheduledToday,
    required this.scheduledTomorrow,
    required this.droppedToday,
  });

  /// عدد المنبهات المجدولة لليوم.
  final int scheduledToday;

  /// عدد المنبهات المجدولة للغد.
  final int scheduledTomorrow;

  /// عدد منبهات اليوم التي لم تُجدول لأن iOS يسمح بـ 64 فقط.
  final int droppedToday;

  /// إجمالي المنبهات المجدولة.
  int get scheduled => scheduledToday + scheduledTomorrow;
}

/// سجل منبه مجدول — يُحفظ في SharedPreferences ليعرف معالج زر
/// "إغلاق" أي المنبهات المتبقية لنفس الصلاة في نفس اليوم.
class ScheduledAlarmRecord {
  const ScheduledAlarmRecord({
    required this.id,
    required this.prayerKey,
    required this.date,
    required this.alarmTime,
  });

  factory ScheduledAlarmRecord.fromJson(Map<String, dynamic> json) {
    // توافق مع سجلات قديمة (v1.0.3) كانت تحفظ المعرّف رقمًا؛
    // معرّفات AlarmKit نصوص UUID، ومعرّفات الإشعارات أرقام كنصوص.
    final rawId = json['id'];
    return ScheduledAlarmRecord(
      id: rawId is int ? '$rawId' : rawId as String,
      prayerKey: json['prayerKey'] as String,
      date: json['date'] as String,
      alarmTime: DateTime.parse(json['alarmTime'] as String),
    );
  }

  /// معرّف المنبه: UUID لمنبهات AlarmKit، أو رقم الإشعار كنص
  /// لمنبهات الإشعارات الاحتياطية.
  final String id;
  final String prayerKey;

  /// تاريخ يوم الصلاة بصيغة yyyy-MM-dd.
  final String date;
  final DateTime alarmTime;

  Map<String, dynamic> toJson() => {
        'id': id,
        'prayerKey': prayerKey,
        'date': date,
        'alarmTime': alarmTime.toIso8601String(),
      };
}

/// إشعارات المنبهات المحلية — المسار الاحتياطي لمنبهات الصلاة.
///
/// المسار الأساسي منذ v1.0.4 هو منبهات نظام AlarmKit (iOS 26+)
/// عبر محرك المنبهات؛ هذا المسار يُستخدم فقط على iOS أقدم من 26،
/// أو كبديل لمنبه واحد عندما يصل AlarmKit لحدّه الأقصى غير المعلن.
///
/// ملاحظة iOS: تطبيقات الطرف الثالث لا تستطيع إضافة منبهات إلى
/// تطبيق الساعة المدمج؛ المنبهات هنا إشعارات مجدولة بصوت.
///
/// قاعدة مهمة عن الإذن: iOS يعرض طلب إذن الإشعارات مرة واحدة فقط.
/// إن رفضه المستخدم (أو لم يُطلب أبدًا) فلن ترنّ أي منبهات، ولن
/// يظهر الطلب مرة أخرى مهما حاول التطبيق. لذلك يطلب التطبيق الإذن
/// عند أول تشغيل مع شرح السبب، ويفحص الحالة عند كل فتح، وإن كانت
/// مرفوضة يعرض تحذيرًا دائمًا مع زر يفتح إعدادات الآيفون.
class NotificationService {
  static const String categoryId = 'prayer_alarm';
  static const String actionSnooze = 'snooze';
  static const String actionDismiss = 'dismiss';

  /// زر "استمرار" الثالث (موافقة يوسف 2026-12-10): يلغي المنبه
  /// الذي يرنّ فقط، من غير إعادة رنين ومن غير إلغاء باقي منبهات
  /// نفس الصلاة في نفس اليوم. تنبيه AlarmKit نفسه يرسم زرّين
  /// فقط، فالزر الثالث يظهر هنا (المسار الاحتياطي) وفي شاشة
  /// الرنين داخل التطبيق وفي Live Activity.
  static const String actionContinue = 'continue';
  static const int maxPending = 64; // حد iOS للإشعارات المعلّقة
  static const int snoozeNotificationId = 999999;
  static const int testNotificationId = 999998;

  static const String _registryKey = 'scheduled_alarms_registry';
  static const String _permissionRequestedKey =
      'notification_permission_requested';
  static const _settingsChannel = MethodChannel('prayer_alarm/settings');

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  /// تهيئة الإشعارات + فئات الأزرار. يُستدعى مرة عند بدء التطبيق.
  /// [onForegroundAction] تُستدعى عند ضغط زر بينما التطبيق مفتوح.
  Future<void> init({
    required Future<void> Function(NotificationResponse response)
        onForegroundAction,
  }) async {
    if (_initialized) return;
    final iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestSoundPermission: false,
      requestBadgePermission: false,
      notificationCategories: [
        DarwinNotificationCategory(
          categoryId,
          actions: [
            DarwinNotificationAction.plain(
              actionSnooze,
              'غفوة',
            ),
            DarwinNotificationAction.plain(
              actionDismiss,
              'إيقاف',
              options: {DarwinNotificationActionOption.destructive},
            ),
            DarwinNotificationAction.plain(
              actionContinue,
              'استمرار',
            ),
          ],
        ),
      ],
    );
    await _plugin.initialize(
      InitializationSettings(iOS: iosSettings),
      onDidReceiveNotificationResponse: onForegroundAction,
      onDidReceiveBackgroundNotificationResponse:
          _onBackgroundNotificationResponse,
    );
    _initialized = true;
  }

  /// ضغط زر في الإشعار بينما التطبيق في الخلفية أو مغلق:
  /// يعمل في isolate منفصل، فيعيد تهيئة الإضافات ثم يعالج الزر.
  @pragma('vm:entry-point')
  static Future<void> _onBackgroundNotificationResponse(
    NotificationResponse response,
  ) async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Africa/Cairo'));
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      const InitializationSettings(
        iOS: DarwinInitializationSettings(),
      ),
    );
    await handleAction(response, plugin);
  }

  /// معالجة زر في إشعار، في المقدمة أو الخلفية:
  /// - غفوة: يجدول تذكيرًا واحدًا بعد مدة الغفوة المختارة.
  /// - إيقاف: يلغي المنبهات المتبقية لنفس الصلاة في نفس اليوم فقط
  ///   (منبهات الغد لنفس الصلاة تبقى مجدولة، والصلاة نفسها لا تُلغى).
  /// - استمرار: لا يفعل شيئًا عمدًا — الإشعار نفسه يُغلَق بضغط
  ///   الزر، والمنبه الذي رنّ انتهى، وباقي منبهات نفس الصلاة في
  ///   نفس اليوم تبقى مجدولة وتكمل في مواعيدها، من غير إعادة رنين.
  static Future<void> handleAction(
    NotificationResponse response,
    FlutterLocalNotificationsPlugin plugin,
  ) async {
    final payload = response.payload ?? '';
    if (response.actionId == actionContinue) {
      // استمرار: إلغاء المنبه الذي يرنّ فقط — لا غفوة ولا إلغاء
      // للباقي. لا حاجة لأي عمل: السجل يُترك كما هو فتبقى باقي
      // المنبهات مجدولة.
      return;
    }
    if (response.actionId == actionDismiss) {
      await cancelRemainingWith(plugin, payload);
      return;
    }
    if (response.actionId != actionSnooze) return;
    final parts = payload.split('|');
    final prefs = await SharedPreferences.getInstance();
    final sound = prefs.getString('sound') ?? 'default';
    final snoozeMinutes = prefs.getInt('snooze_minutes') ?? 5;
    if (parts.isNotEmpty && parts[0] == 'alarm' && parts.length >= 4) {
      await scheduleSnoozeWith(
        plugin,
        prayerKey: parts[1],
        date: parts[3],
        minutes: int.tryParse(parts[2]) ?? snoozeMinutes,
        sound: sound,
      );
    } else if (parts.isNotEmpty && parts[0] == 'snoozed' &&
        parts.length >= 3) {
      await scheduleSnoozeWith(
        plugin,
        prayerKey: parts[1],
        date: parts[2],
        minutes: snoozeMinutes,
        sound: sound,
      );
    }
  }

  /// معالجة زر في إشعار بينما التطبيق مفتوح.
  Future<void> handleForegroundAction(NotificationResponse response) =>
      handleAction(response, _plugin);

  /// فحص حالة إذن الإشعارات الحالية (بدون عرض أي طلب).
  ///
  /// ملاحظة: `checkPermissions` لا يفرّق بين "لم يُطلب بعد" و"مرفوض"،
  /// فكلاهما يعطي isEnabled=false. نفرّق بينهما بعلامة محفوظة تُسجَّل
  /// عند أول طلب إذن: إن لم تُسجَّل فالحالة "لم يُطلب بعد".
  Future<NotificationPermissionStatus> checkPermissionStatus() async {
    try {
      final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();
      if (ios == null) return NotificationPermissionStatus.denied;
      final options = await ios.checkPermissions();
      // المنبه يحتاج الإشعار وصوته معًا؛ صوت مغلق = منبه صامت
      // (بانر يصل بدون رنين).
      if (options != null && options.isEnabled) {
        return options.isSoundEnabled
            ? NotificationPermissionStatus.granted
            : NotificationPermissionStatus.soundOff;
      }
      final prefs = await SharedPreferences.getInstance();
      final requested = prefs.getBool(_permissionRequestedKey) ?? false;
      return requested
          ? NotificationPermissionStatus.denied
          : NotificationPermissionStatus.notDetermined;
    } catch (_) {
      return NotificationPermissionStatus.notDetermined;
    }
  }

  /// طلب إذن الإشعارات من المستخدم (iOS) — يعرض طلب النظام مرة
  /// واحدة فقط؛ إن كان مرفوضًا من قبل فلن يظهر شيء ويرجع false.
  Future<bool> requestPermissions() async {
    try {
      final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();
      if (ios == null) return false;
      final granted =
          await ios.requestPermissions(
            alert: true,
            sound: true,
            badge: true,
          ) ??
          false;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_permissionRequestedKey, true);
      return granted;
    } catch (_) {
      return false;
    }
  }

  /// فتح صفحة إعدادات التطبيق في إعدادات iOS (عبر MethodChannel في
  /// AppDelegate) حتى يفعّل المستخدم الإشعارات يدويًا.
  Future<bool> openAppSettings() async {
    try {
      return await _settingsChannel.invokeMethod<bool>('openAppSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// جدولة كل منبهات [days] المفعّلة حسب [settings] (المسار
  /// الاحتياطي على iOS أقدم من 26).
  ///
  /// منبه واحد لكل وقت (منبه كل دقيقة حتى وقت الصلاة) — لا سلاسل:
  /// منبه النظام (AlarmKit) يرنّ حتى يُوقَف، وهذا المسار يجدول
  /// إشعارًا واحدًا بصوت رنين ~29 ثانية لكل منبه.
  /// منبهات اليوم أولًا (بحد أقصى [maxPending] إشعارًا — حد iOS)، ثم
  /// منبهات الغد بما يتبقى من أماكن. منبهات اليوم لا تُسقَط أبدًا
  /// لصالح الغد؛ وإن تجاوزت 64 يُعاد عدد المسقَطة في النتيجة ليُحذَّر
  /// المستخدم. تعيد [ScheduleResult] بعدد المجدول والمسقَط.
  Future<ScheduleResult> scheduleAlarms(
    List<PrayerDay> days,
    SettingsService settings,
  ) async {
    await _plugin.cancelAll();
    final now = DateTime.now();
    final todayKey = _dateKey(now);
    final todayAlarms = <_PendingAlarm>[];
    final tomorrowAlarms = <_PendingAlarm>[];
    for (final day in days) {
      final target =
          _dateKey(day.date) == todayKey ? todayAlarms : tomorrowAlarms;
      for (final prayer in Prayer.values) {
        if (!settings.enabled[prayer]!) continue;
        final prayerTime = day.times[prayer]!;
        for (final alarmTime in AlarmLogic.alarmTimesFor(
          prayerTime,
          settings.counts[prayer]!,
        )) {
          if (alarmTime.isAfter(now.add(const Duration(seconds: 30)))) {
            target.add(
              _PendingAlarm(
                prayer: prayer,
                prayerTime: prayerTime,
                alarmTime: alarmTime,
                dayDate: day.date,
              ),
            );
          }
        }
      }
    }
    todayAlarms.sort((a, b) => a.alarmTime.compareTo(b.alarmTime));
    tomorrowAlarms.sort((a, b) => a.alarmTime.compareTo(b.alarmTime));
    final todayToSchedule = todayAlarms.take(maxPending).toList();
    final droppedToday = todayAlarms.length - todayToSchedule.length;
    final remainingSlots = maxPending - todayToSchedule.length;
    final tomorrowToSchedule = tomorrowAlarms.take(remainingSlots).toList();
    final toSchedule = [...todayToSchedule, ...tomorrowToSchedule];
    final registry = <ScheduledAlarmRecord>[];
    var id = 1;
    for (final alarm in toSchedule) {
      final minutesLeft = AlarmLogic.minutesBefore(
        alarm.prayerTime,
        alarm.alarmTime,
      );
      await _plugin.zonedSchedule(
        id,
        'Prayer Alarm',
        _alarmBody(alarm.prayer, minutesLeft),
        tz.TZDateTime.from(alarm.alarmTime, tz.local),
        NotificationDetails(
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBanner: true,
            presentSound: true,
            sound: SettingsService.notificationSoundFile(settings.sound),
            categoryIdentifier: categoryId,
            interruptionLevel: InterruptionLevel.timeSensitive,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload:
            'alarm|${alarm.prayer.key}|${settings.snoozeMinutes}|${_dateKey(alarm.dayDate)}',
      );
      registry.add(
        ScheduledAlarmRecord(
          id: '$id',
          prayerKey: alarm.prayer.key,
          date: _dateKey(alarm.dayDate),
          alarmTime: alarm.alarmTime,
        ),
      );
      id++;
    }
    final prefs = await SharedPreferences.getInstance();
    await _writeRegistry(prefs, registry);
    return ScheduleResult(
      scheduledToday: todayToSchedule.length,
      scheduledTomorrow: tomorrowToSchedule.length,
      droppedToday: droppedToday,
    );
  }

  /// جدولة إشعار منبه واحد بمعرّف رقمي كنص (يستخدمه محرك المنبهات
  /// كبديل عند وصول AlarmKit لحدّه الأقصى). لا يمسّ السجل؛ المتصل
  /// هو من يضيف السجل المعاد. يعيد سجل المنبه المجدول.
  Future<ScheduledAlarmRecord> scheduleSingleAlarm({
    required String id,
    required Prayer prayer,
    required DateTime prayerTime,
    required DateTime alarmTime,
    required DateTime dayDate,
    required SettingsService settings,
  }) async {
    final minutesLeft = AlarmLogic.minutesBefore(prayerTime, alarmTime);
    await _plugin.zonedSchedule(
      int.parse(id),
      'Prayer Alarm',
      _alarmBody(prayer, minutesLeft),
      tz.TZDateTime.from(alarmTime, tz.local),
      NotificationDetails(
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBanner: true,
          presentSound: true,
          sound: SettingsService.notificationSoundFile(settings.sound),
          categoryIdentifier: categoryId,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload:
          'alarm|${prayer.key}|${settings.snoozeMinutes}|${_dateKey(dayDate)}',
    );
    return ScheduledAlarmRecord(
      id: id,
      prayerKey: prayer.key,
      date: _dateKey(dayDate),
      alarmTime: alarmTime,
    );
  }

  /// قراءة سجل المنبهات المجدولة (يستخدمه محرك المنبهات).
  Future<List<ScheduledAlarmRecord>> readRegistry() async {
    final prefs = await SharedPreferences.getInstance();
    return _readRegistry(prefs);
  }

  /// كتابة سجل المنبهات المجدولة (يستخدمه محرك المنبهات).
  Future<void> writeRegistry(List<ScheduledAlarmRecord> records) async {
    final prefs = await SharedPreferences.getInstance();
    await _writeRegistry(prefs, records);
  }

  /// إلغاء إشعارات بمعرّفاتها النصية (أرقام كنصوص) — تُتجاهل
  /// المعرّفات غير الرقمية (معرّفات AlarmKit).
  Future<void> cancelNotificationIds(List<String> ids) async {
    for (final id in ids) {
      final numeric = int.tryParse(id);
      if (numeric != null) {
        await _plugin.cancel(numeric);
      }
    }
  }

  /// جدولة منبه غفوة واحد بعد [minutes] دقيقة (من داخل التطبيق).
  Future<void> scheduleSnooze({
    required String prayerKey,
    required String date,
    required int minutes,
    String sound = 'default',
  }) =>
      scheduleSnoozeWith(
        _plugin,
        prayerKey: prayerKey,
        date: date,
        minutes: minutes,
        sound: sound,
      );

  /// جدولة منبه غفوة واحد بعد [minutes] دقيقة (نسخة ثابتة تُستخدم
  /// من معالج الإشعارات في المقدمة والخلفية).
  /// [sound] هو الصوت المختار حاليًا في الإعدادات.
  static Future<void> scheduleSnoozeWith(
    FlutterLocalNotificationsPlugin plugin, {
    required String prayerKey,
    required String date,
    required int minutes,
    String sound = 'default',
  }) async {
    await plugin.zonedSchedule(
      snoozeNotificationId,
      'Prayer Alarm',
      'Snooze: reminder for ${_prayerName(prayerKey)} prayer',
      tz.TZDateTime.from(
        DateTime.now().add(Duration(minutes: minutes)),
        tz.local,
      ),
      NotificationDetails(
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBanner: true,
          presentSound: true,
          sound: SettingsService.notificationSoundFile(sound),
          categoryIdentifier: categoryId,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: 'snoozed|$prayerKey|$date',
    );
  }

  /// إلغاء المنبهات المتبقية لنفس الصلاة في نفس اليوم عند ضغط
  /// "إغلاق" على إشعار منبه — من داخل التطبيق.
  /// تعيد عدد المنبهات الملغاة.
  Future<int> cancelRemainingAlarmsForPrayer(String payload) =>
      cancelRemainingWith(_plugin, payload);

  /// إلغاء المنبهات المتبقية لنفس الصلاة في نفس اليوم (نسخة ثابتة
  /// تُستخدم من معالج الإشعارات في المقدمة والخلفية).
  ///
  /// يقرأ الـ payload ليعرف الصلاة واليوم، ثم يلغي من السجل كل
  /// منبهات تلك الصلاة في ذلك اليوم التي لم يحن وقتها بعد.
  /// منبهات الغد والصلوات الأخرى لا تُمسّ، والصلاة نفسها تبقى مفعّلة.
  /// المنبه التجريبي ('test') يُلغى بنفس الطريقة.
  static Future<int> cancelRemainingWith(
    FlutterLocalNotificationsPlugin plugin,
    String payload,
  ) async {
    final parts = payload.split('|');
    String? prayerKey;
    String? date;
    if (parts.isNotEmpty && parts[0] == 'alarm' && parts.length >= 4) {
      prayerKey = parts[1];
      date = parts[3];
    } else if (parts.isNotEmpty && parts[0] == 'snoozed' &&
        parts.length >= 3) {
      prayerKey = parts[1];
      date = parts[2];
    } else if (parts.isNotEmpty && parts[0] == 'test' &&
        parts.length >= 4) {
      prayerKey = parts[1];
      date = parts[3];
    } else {
      return 0;
    }
    final prefs = await SharedPreferences.getInstance();
    final registry = _readRegistry(prefs);
    final ids = idsToCancelForDismiss(
      registry: registry,
      prayerKey: prayerKey,
      date: date,
      now: DateTime.now(),
    );
    // إلغاء عبر المسارين معًا (انظر _cancelIds): الأرقام إشعارات،
    // وUUID منبهات نظام. هذا هو إصلاح خلل v1.0.4 — زر "إغلاق" كان
    // يلغي الأرقام فقط فتبقى منبهات النظام لنفس الصلاة ترنّ.
    await _cancelIds(plugin, ids);
    if (ids.isNotEmpty) {
      await _writeRegistry(prefs, registryAfterCancel(registry, ids));
    }
    return ids.length;
  }

  /// إلغاء معرّفات عبر المسار الصحيح لكل منها: أرقام عبر الإشعارات،
  /// وUUID عبر AlarmKit. أي فشل في مسار (مثلًا AlarmKit غير متاح
  /// في isolate الخلفية) يُتجاهل بهدوء — المسار الآخر يكمل،
  /// ومنبهات النظام يوقفها أيضًا intent "إيقاف" في Swift وشاشة
  /// الرنين داخل التطبيق.
  static Future<void> _cancelIds(
    FlutterLocalNotificationsPlugin plugin,
    List<String> ids,
  ) async {
    for (final id in ids) {
      final numeric = int.tryParse(id);
      if (numeric != null) {
        try {
          await plugin.cancel(numeric);
        } catch (_) {}
      } else {
        try {
          await AlarmKit.instance.cancel(id);
        } catch (_) {}
      }
    }
  }

  /// المنطق الخالص المشترك لمساري الإلغاء — دالة واحدة يستخدمها
  /// "إغلاق" وإطفاء مفتاح الصلاة معًا:
  /// - عند "إغلاق": نفس الصلاة + نفس اليوم ([date] معيّن).
  /// - عند إطفاء المفتاح: نفس الصلاة + كل الأيام ([date] = null).
  /// في الحالتين: المنبهات التي حان وقتها لا تُلغى (انتهت أصلًا)،
  /// والصلوات الأخرى لا تُمسّ.
  ///
  /// المعرّفات نصوص: UUID لمنبهات AlarmKit، وأرقام كنصوص لمنبهات
  /// الإشعارات. نفس المنطق يستخدمه intent "إيقاف" في Swift
  /// (StopPrayerAlarmsIntent) لمنبهات النظام.
  static List<String> idsToCancel({
    required List<ScheduledAlarmRecord> registry,
    required String prayerKey,
    String? date,
    required DateTime now,
  }) {
    return registry
        .where(
          (r) =>
              r.prayerKey == prayerKey &&
              (date == null || r.date == date) &&
              r.alarmTime.isAfter(now),
        )
        .map((r) => r.id)
        .toList();
  }

  /// المنطق الخالص لقرار الإلغاء عند "إغلاق": معرّفات المنبهات
  /// المتبقية (وقتها في المستقبل) لنفس الصلاة وفي نفس اليوم فقط.
  /// منبهات الغد والصلوات الأخرى والمنبهات التي حان وقتها لا تُمسّ.
  static List<String> idsToCancelForDismiss({
    required List<ScheduledAlarmRecord> registry,
    required String prayerKey,
    required String date,
    required DateTime now,
  }) {
    return idsToCancel(
      registry: registry,
      prayerKey: prayerKey,
      date: date,
      now: now,
    );
  }

  /// معرّفات المنبهات المتبقية لصلاة معيّنة في كل الأيام (اليوم وغدًا)
  /// — تُستخدم عند إطفاء مفتاح الصلاة.
  static List<String> idsToCancelForPrayerOff({
    required List<ScheduledAlarmRecord> registry,
    required String prayerKey,
    required DateTime now,
  }) {
    return idsToCancel(
      registry: registry,
      prayerKey: prayerKey,
      now: now,
    );
  }

  /// السجل بعد حذف المنبهات الملغاة (خالص، قابل للاختبار).
  static List<ScheduledAlarmRecord> registryAfterCancel(
    List<ScheduledAlarmRecord> registry,
    List<String> cancelledIds,
  ) {
    return registry.where((r) => !cancelledIds.contains(r.id)).toList();
  }

  /// إلغاء كل المنبهات المجدولة لصلاة معيّنة (اليوم وغدًا) — يُستدعى
  /// فور إطفاء مفتاح الصلاة، حتى لا تصل منبهات صلاة أطفأها المستخدم.
  /// لا يمسّ الصلوات الأخرى، ولا يغيّر إعدادات الصلاة نفسها؛ إعادة
  /// تشغيل المفتاح تعيد جدولة منبهاتها.
  /// تعيد عدد المنبهات الملغاة.
  Future<int> cancelAllAlarmsForPrayer(Prayer prayer) async {
    final prefs = await SharedPreferences.getInstance();
    final registry = _readRegistry(prefs);
    final ids = idsToCancelForPrayerOff(
      registry: registry,
      prayerKey: prayer.key,
      now: DateTime.now(),
    );
    await _cancelIds(_plugin, ids);
    if (ids.isNotEmpty) {
      await _writeRegistry(prefs, registryAfterCancel(registry, ids));
    }
    return ids.length;
  }

  /// جدولة منبه تجريبي واحد بعد [delay] (افتراضي ثانية واحدة)
  /// بالصوت المختار حاليًا، مع زرّي غفوة/إغلاق — للتحقق أن المنبهات
  /// ترن فعلًا. الإشعار نفسه مكتوب عليه أنه تجريبي.
  ///
  /// منبه تجريبي واحد فقط (لا سلسلة): على مسار AlarmKit يرنّ منبه
  /// النظام حتى يُوقَف، وهنا إشعار واحد بصوت رنين ~29 ثانية.
  /// يُسجَّل في السجل بمفتاح 'test' حتى يوقفه زر "إغلاق" إن ضغطه
  /// المستخدم أثناء الرنين.
  Future<void> scheduleTestAlarm(
    SettingsService settings, {
    Duration delay = const Duration(seconds: 1),
  }) async {
    final now = DateTime.now();
    final dateKey = _dateKey(now);
    final prefs = await SharedPreferences.getInstance();
    final registry =
        _readRegistry(prefs).where((r) => r.prayerKey != 'test').toList();
    final at = now.add(delay);
    await _plugin.zonedSchedule(
      testNotificationId,
      'Prayer Alarm',
      'Test alarm — this is how the prayer alarm will ring',
      tz.TZDateTime.from(at, tz.local),
      NotificationDetails(
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBanner: true,
          presentSound: true,
          sound: SettingsService.notificationSoundFile(settings.sound),
          categoryIdentifier: categoryId,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: 'test|test|${settings.snoozeMinutes}|$dateKey',
    );
    registry.add(
      ScheduledAlarmRecord(
        id: '$testNotificationId',
        prayerKey: 'test',
        date: dateKey,
        alarmTime: at,
      ),
    );
    await _writeRegistry(prefs, registry);
  }

  Future<void> cancelAll() async {
    await _plugin.cancelAll();
    final prefs = await SharedPreferences.getInstance();
    await _writeRegistry(prefs, []);
  }

  static String _alarmBody(Prayer prayer, int minutesLeft) {
    if (minutesLeft <= 0) {
      return '${prayer.englishName} prayer alarm — it\'s time to pray';
    }
    if (minutesLeft == 1) {
      return '${prayer.englishName} prayer alarm — in 1 minute';
    }
    return '${prayer.englishName} prayer alarm — in $minutesLeft minutes';
  }

  static String _prayerName(String key) {
    for (final prayer in Prayer.values) {
      if (prayer.key == key) return prayer.englishName;
    }
    return key;
  }

  static String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static List<ScheduledAlarmRecord> _readRegistry(
    SharedPreferences prefs,
  ) {
    final raw = prefs.getString(_registryKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map(
            (e) => ScheduledAlarmRecord.fromJson(e as Map<String, dynamic>),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _writeRegistry(
    SharedPreferences prefs,
    List<ScheduledAlarmRecord> records,
  ) async {
    await prefs.setString(
      _registryKey,
      jsonEncode(records.map((r) => r.toJson()).toList()),
    );
  }
}

class _PendingAlarm {
  _PendingAlarm({
    required this.prayer,
    required this.prayerTime,
    required this.alarmTime,
    required this.dayDate,
  });

  final Prayer prayer;
  final DateTime prayerTime;
  final DateTime alarmTime;
  final DateTime dayDate;
}
