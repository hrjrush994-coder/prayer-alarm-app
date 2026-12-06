import 'package:shared_preferences/shared_preferences.dart';

import '../models/prayer.dart';

/// إعدادات المنبهات — تُحفظ محليًا.
///
/// - عدد المنبهات قبل كل صلاة (1–10، الافتراضي 5): منبه كل دقيقة
///   حتى وقت الصلاة.
/// - صوت المنبه: "alarm" (صوت مخصص مرفق بالتطبيق) أو "default".
/// - مدة الغفوة بالدقائق (الافتراضي 5).
class SettingsService {
  static const _defaultCount = 5;
  static const _defaultSnoozeMinutes = 5;

  Map<Prayer, bool> enabled = {for (final p in Prayer.values) p: true};
  Map<Prayer, int> counts = {for (final p in Prayer.values) p: _defaultCount};
  String sound = 'alarm';
  int snoozeMinutes = _defaultSnoozeMinutes;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    for (final p in Prayer.values) {
      enabled[p] = prefs.getBool('enabled_${p.key}') ?? true;
      counts[p] =
          (prefs.getInt('count_${p.key}') ?? _defaultCount).clamp(1, 10);
    }
    sound = prefs.getString('sound') ?? 'alarm';
    snoozeMinutes = prefs.getInt('snooze_minutes') ?? _defaultSnoozeMinutes;
  }

  Future<void> setEnabled(Prayer prayer, bool value) async {
    enabled[prayer] = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('enabled_${prayer.key}', value);
  }

  Future<void> setCount(Prayer prayer, int value) async {
    counts[prayer] = value.clamp(1, 10);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('count_${prayer.key}', counts[prayer]!);
  }

  Future<void> setSound(String value) async {
    sound = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('sound', value);
  }

  Future<void> setSnoozeMinutes(int value) async {
    snoozeMinutes = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('snooze_minutes', value);
  }
}
