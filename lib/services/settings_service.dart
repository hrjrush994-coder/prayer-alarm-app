import 'package:shared_preferences/shared_preferences.dart';

import '../models/prayer.dart';

/// إعدادات المنبهات — تُحفظ محليًا.
///
/// - عدد المنبهات قبل كل صلاة (1–10، الافتراضي 5): منبه كل دقيقة
///   حتى وقت الصلاة.
/// - صوت المنبه: اسم ملف الصوت بدون الامتداد ('alarm'، 'chime'،
///   'beep'، 'gentle') أو 'default' للصوت الافتراضي للآيفون.
///   كل صوت مخصص مرفق بالتطبيق كملف ‎.wav في حزمة iOS.
/// - مدة الغفوة بالدقائق (1–60، الافتراضي 5).
class SettingsService {
  static const _defaultCount = 5;
  static const _defaultSnoozeMinutes = 5;

  /// أقل وأقصى مدة غفوة يقبلها التطبيق (بالدقائق).
  static const minSnoozeMinutes = 1;
  static const maxSnoozeMinutes = 60;

  /// الأصوات المتاحة: (القيمة المخزنة، الاسم المعروض).
  /// 'default' تعني الصوت الافتراضي لنظام iOS.
  static const List<(String, String)> soundOptions = [
    ('alarm', 'صوت منبه مخصص'),
    ('chime', 'نغمة هادئة'),
    ('beep', 'رنين متقطع'),
    ('gentle', 'جرس ناعم'),
    ('default', 'الصوت الافتراضي للآيفون'),
  ];

  /// اسم ملف صوت الإشعار في حزمة iOS، أو null للصوت الافتراضي.
  static String? notificationSoundFile(String sound) =>
      sound == 'default' ? null : '$sound.wav';

  /// تحليل مدة غفوة يكتبها المستخدم: عدد صحيح بين 1 و60 دقيقة،
  /// أو null إذا كانت غير صالحة.
  static int? parseSnoozeMinutes(String input) {
    final value = int.tryParse(input.trim());
    if (value == null) return null;
    if (!isValidSnoozeMinutes(value)) return null;
    return value;
  }

  static bool isValidSnoozeMinutes(int value) =>
      value >= minSnoozeMinutes && value <= maxSnoozeMinutes;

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
    snoozeMinutes =
        (prefs.getInt('snooze_minutes') ?? _defaultSnoozeMinutes).clamp(
      minSnoozeMinutes,
      maxSnoozeMinutes,
    );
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
    snoozeMinutes = value.clamp(minSnoozeMinutes, maxSnoozeMinutes);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('snooze_minutes', snoozeMinutes);
  }
}
