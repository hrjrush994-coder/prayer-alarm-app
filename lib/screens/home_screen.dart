import 'dart:async';

import 'package:alarm_kit/alarm_kit.dart';
import 'package:flutter/material.dart';

import '../models/prayer.dart';
import '../services/alarm_engine.dart';
import '../services/notification_service.dart';
import '../services/prayer_times_service.dart';
import '../services/settings_service.dart';
import '../widgets/permission_warning_banner.dart';
import 'settings_screen.dart';

const _green = Color(0xFF0B6B4F);
const _greenDark = Color(0xFF084E3A);
const _gold = Color(0xFFC9A227);
const _bg = Color(0xFFF7F3E8);

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with WidgetsBindingObserver {
  final _timesService = PrayerTimesService();
  final _settings = SettingsService();
  final _notifications = NotificationService();
  late final AlarmEngine _engine;

  PrayerDay? _today;
  PrayerDay? _tomorrow;
  bool _loading = true;
  bool _refreshing = false;
  String? _statusMessage;
  DateTime _now = DateTime.now();
  Timer? _timer;

  /// حالة إذن المنبهات (null = لم تُفحص بعد).
  EnginePermissionStatus? _permissionStatus;

  /// هل يدعم الجهاز منبهات النظام (iOS 26+)؟ null = لم يُفحص بعد.
  bool? _alarmKitAvailable;

  /// اشتراك بث منبهات النظام لعرض شاشة رنين داخل التطبيق.
  StreamSubscription<List<Alarm>>? _alarmUpdatesSub;

  /// معرّف المنبه الذي تعرض شاشة الرنين له الآن (null = لا شاشة).
  String? _ringingAlarmId;
  bool _ringingDialogShown = false;

  @override
  void initState() {
    super.initState();
    _engine = AlarmEngine(notifications: _notifications);
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    // بعد تحميل المواقيت: إن لم يُطلب إذن المنبهات من قبل،
    // نشرح للمستخدم ونطلبه — بدونه لن يرنّ أي منبه.
    _load().then((_) => _checkPermissionOnFirstLaunch());
    // شاشة رنين داخل التطبيق: عندما يرنّ منبه والتطبيق مفتوح،
    // iOS لا يعرض شاشة القفل الكاملة (بانر فقط)، فنعرض نحن شاشة
    // رنين بثلاثة أزرار: إيقاف وغفوة واستمرار.
    _alarmUpdatesSub = _engine.alarmUpdates.listen(
      _onAlarmUpdates,
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _alarmUpdatesSub?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  /// عند رنين منبه نظام والتطبيق مفتوح نعرض شاشة رنين داخلية؛
  /// وعند توقفه (من أي سطح: شاشة القفل أو Live Activity أو هنا)
  /// نغلقها. سطح الإيقاف الثالث بعد زر منبه النظام نفسه وزر
  /// Live Activity — مهم لأن شاشة القفل الكاملة تختفي نهائيًا
  /// إن فتح المستخدم الهاتف بدل ضغط "إيقاف".
  Future<void> _onAlarmUpdates(List<Alarm> alarms) async {
    if (!mounted) return;
    Alarm? ringing;
    for (final alarm in alarms) {
      if (alarm.state == AlarmState.alerting) {
        ringing = alarm;
        break;
      }
    }
    if (ringing == null) {
      if (_ringingDialogShown) _dismissRingingDialog();
      return;
    }
    if (_ringingAlarmId == ringing.id) return;
    if (_ringingDialogShown) _dismissRingingDialog();
    final record = await _engine.recordForAlarmId(ringing.id);
    if (!mounted) return;
    // ربما توقف المنبه أثناء قراءة السجل.
    if (_ringingAlarmId == ringing.id) return;
    _ringingAlarmId = ringing.id;
    Prayer? prayer;
    if (record != null) {
      for (final p in Prayer.values) {
        if (p.key == record.prayerKey) prayer = p;
      }
    }
    final title = record?.prayerKey == 'test'
        ? 'Test Alarm'
        : (prayer == null ? 'Prayer Alarm' : '${prayer.englishName} Prayer');
    _showRingingDialog(ringing.id, title);
  }

  void _showRingingDialog(String alarmId, String title) {
    _ringingDialogShown = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(title, textAlign: TextAlign.center),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.alarm, size: 64, color: _green),
              SizedBox(height: 12),
              Text('The alarm is ringing now', textAlign: TextAlign.center),
            ],
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            ElevatedButton(
              onPressed: () async {
                await _engine.stopRingingAlarm(alarmId);
                _dismissRingingDialog();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              child: const Text('إيقاف'),
            ),
            ElevatedButton(
              onPressed: () async {
                await _engine.snoozeRingingAlarm(alarmId);
                _dismissRingingDialog();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: _green,
                foregroundColor: Colors.white,
              ),
              child: const Text('غفوة'),
            ),
            ElevatedButton(
              onPressed: () async {
                await _engine.continueRingingAlarm(alarmId);
                _dismissRingingDialog();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.grey[600],
                foregroundColor: Colors.white,
              ),
              child: const Text('استمرار'),
            ),
          ],
        ),
      ),
    ).then((_) {
      _ringingDialogShown = false;
      if (_ringingAlarmId == alarmId) _ringingAlarmId = null;
    });
  }

  void _dismissRingingDialog() {
    if (!_ringingDialogShown) return;
    _ringingDialogShown = false;
    _ringingAlarmId = null;
    if (mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }
  }

  /// عند العودة للتطبيق (مثلًا بعد تفعيل المنبهات من إعدادات
  /// الآيفون) نعيد فحص الحالة حتى يختفي التحذير فورًا.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshPermissionStatus();
    }
  }

  Future<void> _refreshPermissionStatus() async {
    final status = await _engine.checkPermissionStatus();
    if (!mounted) return;
    setState(() {
      _permissionStatus = status;
      _alarmKitAvailable = status.viaAlarmKit;
    });
  }

  /// عند أول تشغيل: إن لم يُطلب الإذن بعد، نشرح السبب ونطلبه.
  /// إن كان مرفوضًا من قبل فلن يظهر طلب النظام أبدًا، ويكفي
  /// التحذير الدائم أعلى الشاشة مع زر فتح إعدادات الآيفون.
  Future<void> _checkPermissionOnFirstLaunch() async {
    final status = await _engine.checkPermissionStatus();
    if (!mounted) return;
    setState(() {
      _permissionStatus = status;
      _alarmKitAvailable = status.viaAlarmKit;
    });
    if (status.status != AlarmPermissionStatus.notDetermined) return;
    final viaAlarmKit = status.viaAlarmKit;
    final allow = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(
          viaAlarmKit ? 'Allow Alarms' : 'Allow Notifications',
          textAlign: TextAlign.center,
        ),
        content: Text(
          viaAlarmKit
              ? 'This app uses real system alarms — so it can ring before '
                  'prayer, even when the phone is on silent, you need to '
                  'allow alarms. Without this permission you will not get any alarm.'
              : 'This app is an alarm — so it can ring before prayer you '
                  'need to allow notifications and sound. Without this permission you will not get any alarm.',
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Later'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: _green,
              foregroundColor: Colors.white,
            ),
            child: Text(viaAlarmKit ? 'Allow Alarms' : 'Allow Notifications'),
          ),
        ],
      ),
    );
    if (allow != true || !mounted) return;
    final granted = await _engine.requestPermissions();
    if (!mounted) return;
    setState(
      () => _permissionStatus = EnginePermissionStatus(
        status: granted
            ? AlarmPermissionStatus.granted
            : AlarmPermissionStatus.denied,
        viaAlarmKit: viaAlarmKit,
      ),
    );
    if (!granted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            viaAlarmKit
                ? 'Alarms are off — open iPhone Settings and turn them on so the alarm rings'
                : 'Notifications are off — open iPhone Settings and turn them on so the alarm rings',
          ),
        ),
      );
    }
  }

  /// إعادة جدولة كل المنبهات حسب الإعدادات الحالية (بعد تغيير عدد
  /// المنبهات أو الصوت أو مدة الغفوة، أو إعادة تشغيل صلاة) — فقط إن
  /// كان إذن المنبهات ممنوحًا؛ بدون إذن لا نلغي المنبهات الحالية
  /// وهمًا (الجدولة تلغي الكل أولًا).
  Future<void> _rescheduleIfPermitted() async {
    if (_today == null) return;
    final status = await _engine.checkPermissionStatus();
    if (status.status != AlarmPermissionStatus.granted) return;
    final days = <PrayerDay>[_today!];
    if (_tomorrow != null) days.add(_tomorrow!);
    await _engine.scheduleAlarms(days, _settings);
  }

  /// حوار يظهر عند محاولة ظبط المنبهات والإذن غير ممنوح:
  /// إن لم يُطلب بعد يعرض طلب الإذن، وإن كان مرفوضًا أو صوته مغلقًا
  /// يعرض زر فتح إعدادات الآيفون.
  Future<void> _showPermissionNeededDialog(
    EnginePermissionStatus status,
  ) async {
    final denied = status.status == AlarmPermissionStatus.denied;
    final soundOff = status.status == AlarmPermissionStatus.soundOff;
    final needsSettings = denied || soundOff;
    final viaAlarmKit = status.viaAlarmKit;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          soundOff
              ? 'Notification Sound Is Off'
              : (viaAlarmKit ? 'Alarms Are Off' : 'Notifications Are Off'),
          textAlign: TextAlign.center,
        ),
        content: Text(
          soundOff
              ? 'Notification sound is off in iPhone Settings — alarms '
                  'will arrive as a silent banner with no sound. Open iPhone '
                  'Settings and turn on "Sounds" for this app so the alarm rings.'
              : denied
                  ? (viaAlarmKit
                        ? 'System alarms are denied in iPhone Settings, so no alarm '
                            'will ring. Open iPhone Settings and turn on "Alarms" '
                            'for this app.'
                        : 'Notifications are denied in iPhone Settings, so no alarm '
                            'will ring. Open iPhone Settings and turn on notifications '
                            'and sound for this app.')
                  : (viaAlarmKit
                        ? 'For the alarm to ring, you need to allow system alarms.'
                        : 'For the alarm to ring, you need to allow notifications and sound.'),
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: _green,
              foregroundColor: Colors.white,
            ),
            child: Text(needsSettings ? 'Open iPhone Settings' : 'Allow Now'),
          ),
        ],
      ),
    );
    if (proceed != true || !mounted) return;
    if (needsSettings) {
      await _engine.openAppSettings();
      // عند العودة للتطبيق يعيد didChangeAppLifecycleState الفحص.
    } else {
      final granted = await _engine.requestPermissions();
      if (!mounted) return;
      setState(
        () => _permissionStatus = EnginePermissionStatus(
          status: granted
              ? AlarmPermissionStatus.granted
              : AlarmPermissionStatus.denied,
          viaAlarmKit: viaAlarmKit,
        ),
      );
    }
  }

  Future<void> _load() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    await _settings.load();
    final results = await Future.wait([
      _timesService.getTimings(today),
      _timesService.getTimings(tomorrow),
    ]);
    if (!mounted) return;
    setState(() {
      _today = results[0];
      _tomorrow = results[1];
      _loading = false;
    });
  }

  /// تحديث يدوي للمواقيت من الشبكة (زرار ↻): يعيد الجلب فورًا
  /// ويحدّث العرض، مع مؤشر تحميل صغير في الزرار نفسه.
  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await _timesService.refreshToday();
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mansoura prayer times updated')),
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  /// أي تغيير في الإعدادات (عدد المنبهات، الصوت، الغفوة) يعيد جدولة
  /// المنبهات المجدولة حتى يطبَّق فورًا بدون انتظار ضغطة "ظبط منبهات".
  void _onSettingsChanged() {
    setState(() {});
    _rescheduleIfPermitted();
  }

  /// الصلاة القادمة: من اليوم، وإلا فجر الغد.
  (Prayer, DateTime, bool) _nextPrayer() {
    if (_today != null) {
      final next = AlarmLogic.nextPrayer(_today!.times, _now);
      if (next != null) return (next, _today!.times[next]!, false);
    }
    final fajr = _tomorrow?.times[Prayer.fajr];
    if (fajr != null) return (Prayer.fajr, fajr, true);
    return (Prayer.fajr, _now, false);
  }

  Future<void> _scheduleAll() async {
    if (_today == null) return;
    // بدون إذن منبهات لن يرنّ أي منبه — لا نجدول وهمًا.
    final status = await _engine.checkPermissionStatus();
    if (!mounted) return;
    setState(() {
      _permissionStatus = status;
      _alarmKitAvailable = status.viaAlarmKit;
    });
    if (status.status != AlarmPermissionStatus.granted) {
      await _showPermissionNeededDialog(status);
      return;
    }
    final days = <PrayerDay>[_today!];
    if (_tomorrow != null) days.add(_tomorrow!);
    final result = await _engine.scheduleAlarms(days, _settings);
    if (!mounted) return;
    setState(() {
      _statusMessage = status.viaAlarmKit
          ? '${result.scheduled} system alarms set for today and tomorrow — '
              'they will ring even when the phone is on silent'
          : result.droppedToday > 0
              ? '${result.scheduled} alarms set — note: iOS allows only 64 '
                  'alarms, so ${result.droppedToday} of today\'s alarms were not scheduled. '
                  'Reduce the count per prayer if you want them all.'
              : '${result.scheduled} alarms set for today and tomorrow';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_statusMessage!)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        title: const Text('Prayer Alarm'),
        centerTitle: true,
        actions: [
          _refreshing
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.5,
                    ),
                  ),
                )
              : IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Refresh prayer times',
                  onPressed: _refresh,
                ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(
                    settings: _settings,
                    engine: _engine,
                    onChanged: _onSettingsChanged,
                  ),
                ),
              );
              setState(() {});
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _green))
          : RefreshIndicator(
              color: _green,
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_permissionStatus != null)
                    PermissionWarningBanner(
                      status: _permissionStatus!.status,
                      viaAlarmKit: _permissionStatus!.viaAlarmKit,
                      onRequestPermission: () async {
                        final granted =
                            await _engine.requestPermissions();
                        if (mounted) {
                          setState(
                            () => _permissionStatus = EnginePermissionStatus(
                              status: granted
                                  ? AlarmPermissionStatus.granted
                                  : AlarmPermissionStatus.denied,
                              viaAlarmKit:
                                  _permissionStatus!.viaAlarmKit,
                            ),
                          );
                        }
                      },
                      onOpenSettings: () async {
                        await _engine.openAppSettings();
                      },
                    ),
                  if (_permissionStatus != null) const SizedBox(height: 12),
                  _buildDateHeader(),
                  const SizedBox(height: 16),
                  _buildNextPrayerCard(),
                  const SizedBox(height: 20),
                  const Text(
                    'Daily Prayers',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: _greenDark,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildPrayerList(),
                  const SizedBox(height: 20),
                  _buildScheduleButton(),
                  if (_statusMessage != null) ...[
                    const SizedBox(height: 12),
                    Center(
                      child: Text(
                        _statusMessage!,
                        style: const TextStyle(color: _greenDark),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    _alarmKitAvailable == true
                        ? 'Alarms are real system alarms that ring even when the '
                            'phone is on silent or in Focus mode. '
                            'Open the app once a day to refresh them.'
                        : 'Alarms are sound notifications (no app can add an alarm '
                            'to the Clock app). Open the app once a day to refresh them.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey[600], fontSize: 12),
                  ),
                  if (_alarmKitAvailable != true)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Make sure the mute switch (silent) is off — notifications '
                        'make no sound while the phone is silent (only the iPhone '
                        'Clock rings while silent).',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.grey[600],
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  if (_today != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Prayer times source: ${_today!.source} — Mansoura',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey[600], fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _buildDateHeader() {
    final weekday = _weekdays[_now.weekday - 1];
    final gregorian =
        '$weekday, ${_months[_now.month - 1]} ${_now.day}, ${_now.year}';
    return Column(
      children: [
        Text(
          _today?.hijriDate ?? '',
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: _greenDark,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          gregorian,
          style: TextStyle(fontSize: 14, color: Colors.grey[700]),
        ),
        const SizedBox(height: 4),
        const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.location_on, size: 16, color: _green),
            SizedBox(width: 2),
            Text(
              'Mansoura, Egypt',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: _greenDark,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          AlarmLogic.formatTime(_now),
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: _greenDark,
          ),
        ),
      ],
    );
  }

  Widget _buildNextPrayerCard() {
    final (prayer, time, isTomorrow) = _nextPrayer();
    final remaining = time.difference(_now);
    final alarms = _settings.enabled[prayer]!
        ? AlarmLogic.alarmTimesFor(time, _settings.counts[prayer]!)
        : <DateTime>[];
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _green,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          const Icon(Icons.mosque, color: _gold, size: 36),
          const SizedBox(height: 8),
          Text(
            isTomorrow ? 'Next Prayer (tomorrow)' : 'Next Prayer',
            style: const TextStyle(color: Colors.white70, fontSize: 16),
          ),
          Text(
            prayer.englishName,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 40,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            AlarmLogic.formatTime(time),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 32,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              AlarmLogic.formatCountdown(remaining),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          if (alarms.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'Alarms scheduled before prayer • ${alarms.length} alarms',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: alarms
                  .map(
                    (a) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF7ED491),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        AlarmLogic.formatTime(a),
                        style: const TextStyle(
                          color: _greenDark,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPrayerList() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: Prayer.values.map((prayer) {
          final time = _today!.times[prayer]!;
          final enabled = _settings.enabled[prayer]!;
          final count = _settings.counts[prayer]!;
          return ListTile(
            title: Text(
              prayer.englishName,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: _greenDark,
              ),
            ),
            subtitle: Text(
              '$count alarms before prayer',
              style: TextStyle(color: Colors.grey[600]),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  AlarmLogic.formatTime(time),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                Switch(
                  value: enabled,
                  activeThumbColor: _green,
                  onChanged: (v) async {
                    await _settings.setEnabled(prayer, v);
                    if (!v) {
                      // إطفاء الصلاة يلغي فورًا كل منبهاتها المجدولة
                      // (اليوم وغدًا) حتى لا تصل بعد إطفائها.
                      await _engine.cancelAllForPrayer(prayer);
                    } else {
                      // إعادة التشغيل تعيد جدولة منبهاتها.
                      await _rescheduleIfPermitted();
                    }
                    setState(() {});
                  },
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildScheduleButton() {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton.icon(
        onPressed: _scheduleAll,
        icon: const Icon(Icons.alarm, size: 26),
        label: const Text(
          "Set Today's Alarms",
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: _green,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
        ),
      ),
    );
  }
}
