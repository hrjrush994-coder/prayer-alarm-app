import 'dart:async';

import 'package:flutter/material.dart';

import '../models/prayer.dart';
import '../services/notification_service.dart';
import '../services/prayer_times_service.dart';
import '../services/settings_service.dart';
import 'settings_screen.dart';

const _green = Color(0xFF0B6B4F);
const _greenDark = Color(0xFF084E3A);
const _gold = Color(0xFFC9A227);
const _bg = Color(0xFFF7F3E8);

const _weekdays = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];
const _months = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _timesService = PrayerTimesService();
  final _settings = SettingsService();
  final _notifications = NotificationService();

  PrayerDay? _today;
  PrayerDay? _tomorrow;
  bool _loading = true;
  bool _refreshing = false;
  String? _statusMessage;
  DateTime _now = DateTime.now();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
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
        const SnackBar(content: Text('تم تحديث مواقيت المنصورة')),
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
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
    final granted = await _notifications.requestPermissions();
    if (!granted) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('فعّل الإشعارات من إعدادات الآيفون أولًا'),
        ),
      );
      return;
    }
    final days = <PrayerDay>[_today!];
    if (_tomorrow != null) days.add(_tomorrow!);
    final count = await _notifications.scheduleAlarms(days, _settings);
    if (!mounted) return;
    setState(() {
      _statusMessage = 'تم ظبط $count منبهًا لليوم وغدًا';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تم ظبط $count منبهًا بنجاح')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        title: const Text('منبه الصلاة'),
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
                  tooltip: 'تحديث المواقيت',
                  onPressed: _refresh,
                ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'الإعدادات',
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(
                    settings: _settings,
                    notifications: _notifications,
                    onChanged: () => setState(() {}),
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
                  _buildDateHeader(),
                  const SizedBox(height: 16),
                  _buildNextPrayerCard(),
                  const SizedBox(height: 20),
                  const Text(
                    'الصلوات اليومية',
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
                    'المنبهات إشعارات بصوت (لا يمكن لأي تطبيق إضافة منبه '
                    'لتطبيق الساعة). افتح التطبيق مرة يوميًا لتجديد المنبهات.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey[600], fontSize: 12),
                  ),
                  if (_today != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'مصدر المواقيت: ${_today!.source} — المنصورة',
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
        '$weekday، ${_now.day} ${_months[_now.month - 1]} ${_now.year}';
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
              'المنصورة، مصر',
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
            isTomorrow ? 'الصلاة القادمة (غدًا)' : 'الصلاة القادمة',
            style: const TextStyle(color: Colors.white70, fontSize: 16),
          ),
          Text(
            prayer.arabicName,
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
              'المنبهات المجدولة قبل الصلاة • ${alarms.length} منبهات',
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
              prayer.arabicName,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: _greenDark,
              ),
            ),
            subtitle: Text(
              '$count منبهات قبل الصلاة',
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
          'ظبط منبهات النهاردة',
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
