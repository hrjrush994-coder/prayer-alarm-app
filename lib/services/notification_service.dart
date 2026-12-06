import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/prayer.dart';
import 'settings_service.dart';

/// إشعارات المنبهات المحلية (أسلوب أذكار: إشعار بصوت + زرّا
/// غفوة/إغلاق على شاشة القفل).
///
/// ملاحظة iOS: تطبيقات الطرف الثالث لا تستطيع إضافة منبهات إلى
/// تطبيق الساعة المدمج؛ المنبهات هنا إشعارات مجدولة بصوت.
class NotificationService {
  static const String categoryId = 'prayer_alarm';
  static const String actionSnooze = 'snooze';
  static const String actionDismiss = 'dismiss';
  static const int maxPending = 64; // حد iOS للإشعارات المعلّقة
  static const int snoozeNotificationId = 999999;
  static const int testNotificationId = 999998;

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
              'إغلاق',
              options: {DarwinNotificationActionOption.destructive},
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
  /// يعمل في isolate منفصل، فيعيد تهيئة الإضافات ويجدول الغفوة.
  /// الـ payload يحمل كل ما يلزم: "alarm|<اسم الصلاة>|<مدة الغفوة>".
  /// الصوت يُقرأ من الإعدادات المحفوظة (الصوت المختار حاليًا).
  @pragma('vm:entry-point')
  static Future<void> _onBackgroundNotificationResponse(
    NotificationResponse response,
  ) async {
    if (response.actionId != actionSnooze) return;
    final parts = (response.payload ?? '').split('|');
    if (parts.length < 3) return;
    final prayerName = parts[1];
    final snoozeMinutes = int.tryParse(parts[2]) ?? 5;
    final prefs = await SharedPreferences.getInstance();
    final sound = prefs.getString('sound') ?? 'alarm';
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Africa/Cairo'));
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      const InitializationSettings(
        iOS: DarwinInitializationSettings(),
      ),
    );
    await plugin.zonedSchedule(
      snoozeNotificationId,
      'منبه الصلاة',
      'غفوة: تذكير بصلاة $prayerName',
      tz.TZDateTime.from(
        DateTime.now().add(Duration(minutes: snoozeMinutes)),
        tz.local,
      ),
      NotificationDetails(
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBanner: true,
          presentSound: true,
          sound: SettingsService.notificationSoundFile(sound),
          categoryIdentifier: categoryId,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: 'snoozed|$prayerName',
    );
  }

  /// طلب إذن الإشعارات من المستخدم (iOS).
  Future<bool> requestPermissions() async {
    final ios = _plugin.resolvePlatformSpecificImplementation<
      IOSFlutterLocalNotificationsPlugin
    >();
    if (ios == null) return false;
    return await ios.requestPermissions(
          alert: true,
          sound: true,
          badge: true,
        ) ??
        false;
  }

  /// جدولة كل منبهات [days] المفعّلة حسب [settings].
  ///
  /// تُجدول منبهات اليوم المتبقية أولًا ثم الغد، بحد أقصى
  /// [maxPending] إشعارًا (حد iOS). تعيد عدد المنبهات المجدولة.
  Future<int> scheduleAlarms(
    List<PrayerDay> days,
    SettingsService settings,
  ) async {
    await _plugin.cancelAll();
    final now = DateTime.now();
    final pending = <_PendingAlarm>[];
    for (final day in days) {
      for (final prayer in Prayer.values) {
        if (!settings.enabled[prayer]!) continue;
        final prayerTime = day.times[prayer]!;
        for (final alarmTime
            in AlarmLogic.alarmTimesFor(prayerTime, settings.counts[prayer]!)) {
          if (alarmTime.isAfter(now.add(const Duration(seconds: 30)))) {
            pending.add(
              _PendingAlarm(
                prayer: prayer,
                prayerTime: prayerTime,
                alarmTime: alarmTime,
              ),
            );
          }
        }
      }
    }
    pending.sort((a, b) => a.alarmTime.compareTo(b.alarmTime));
    final toSchedule = pending.take(maxPending).toList();
    var id = 1;
    for (final alarm in toSchedule) {
      final minutesLeft = AlarmLogic.minutesBefore(
        alarm.prayerTime,
        alarm.alarmTime,
      );
      await _plugin.zonedSchedule(
        id++,
        'منبه الصلاة',
        _alarmBody(alarm.prayer, minutesLeft),
        tz.TZDateTime.from(alarm.alarmTime, tz.local),
        NotificationDetails(
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBanner: true,
            presentSound: true,
            sound: SettingsService.notificationSoundFile(settings.sound),
            categoryIdentifier: categoryId,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload:
            'alarm|${alarm.prayer.arabicName}|${settings.snoozeMinutes}',
      );
    }
    return toSchedule.length;
  }

  /// جدولة منبه غفوة واحد بعد [minutes] دقيقة (من داخل التطبيق).
  /// [sound] هو الصوت المختار حاليًا في الإعدادات.
  Future<void> scheduleSnooze(
    String prayerName,
    int minutes, {
    String sound = 'alarm',
  }) async {
    await _plugin.zonedSchedule(
      snoozeNotificationId,
      'منبه الصلاة',
      'غفوة: تذكير بصلاة $prayerName',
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
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: 'snoozed|$prayerName',
    );
  }

  /// جدولة منبه تجريبي بعد [delay] (افتراضي ثانية واحدة) بالصوت
  /// المختار حاليًا، مع زرّي غفوة/إغلاق — للتحقق أن المنبهات
  /// ترن فعلًا. الإشعار نفسه مكتوب عليه أنه تجريبي.
  Future<void> scheduleTestAlarm(
    SettingsService settings, {
    Duration delay = const Duration(seconds: 1),
  }) async {
    await _plugin.zonedSchedule(
      testNotificationId,
      'منبه الصلاة',
      'منبه تجريبي — هكذا سيرن منبه الصلاة',
      tz.TZDateTime.from(DateTime.now().add(delay), tz.local),
      NotificationDetails(
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBanner: true,
          presentSound: true,
          sound: SettingsService.notificationSoundFile(settings.sound),
          categoryIdentifier: categoryId,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: 'test|تجريبي|${settings.snoozeMinutes}',
    );
  }

  Future<void> cancelAll() => _plugin.cancelAll();

  static String _alarmBody(Prayer prayer, int minutesLeft) {
    if (minutesLeft <= 1) {
      return 'صلاة ${prayer.arabicName} بعد دقيقة واحدة';
    }
    return 'صلاة ${prayer.arabicName} بعد $minutesLeft دقائق';
  }
}

class _PendingAlarm {
  _PendingAlarm({
    required this.prayer,
    required this.prayerTime,
    required this.alarmTime,
  });

  final Prayer prayer;
  final DateTime prayerTime;
  final DateTime alarmTime;
}
