import 'dart:convert';

import 'package:adhan/adhan.dart' hide Prayer;
import 'package:hijri/hijri_calendar.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/prayer.dart';

/// جلب مواقيت الصلاة للمنصورة وحفظها محليًا.
///
/// المصدر الأساسي: Aladhan API — الطريقة 5
/// (الهيئة المصرية العامة للمساحة)، timingsByCity للمنصورة.
/// عند فشل الشبكة: حساب محلي بنفس الطريقة عبر حزمة adhan،
/// فالتطبيق يعمل دائمًا حتى بدون إنترنت.
class PrayerTimesService {
  // بادئة الكاش تتضمن المدينة حتى لا تُستخدم مواقيت القاهرة
  // المحفوظة من إصدارات سابقة.
  static const _cachePrefix = 'prayer_times_mansoura_';

  /// المدينة (للعرض وللـ API).
  static const city = 'Mansoura';
  static const cityEnglish = 'Mansoura';
  static const country = 'Egypt';

  /// إحداثيات المنصورة (قرية الخيارية، مركز المنصورة).
  static const mansouraLatitude = 31.0409;
  static const mansouraLongitude = 31.3807;

  static const _method = 5; // الهيئة المصرية العامة للمساحة

  /// مواقيت [date] (اليوم فقط). يستخدم الكاش أولًا، ثم الشبكة،
  /// ثم الحساب المحلي كملاذ أخير.
  Future<PrayerDay> getTimings(DateTime date) async {
    final day = DateTime(date.year, date.month, date.day);
    final cached = await _readCache(day);
    if (cached != null) return cached;

    final fromApi = await _fetchFromApi(day);
    if (fromApi != null) {
      await _writeCache(day, fromApi);
      return fromApi;
    }

    final local = calculateLocally(day);
    await _writeCache(day, local);
    return local;
  }

  /// يجبر تحديث مواقيت اليوم من الشبكة (عند سحب التحديث يدويًا).
  Future<PrayerDay> refreshToday() async {
    final day = DateTime.now();
    final today = DateTime(day.year, day.month, day.day);
    final fromApi = await _fetchFromApi(today);
    if (fromApi != null) {
      await _writeCache(today, fromApi);
      return fromApi;
    }
    return getTimings(today);
  }

  Future<PrayerDay?> _fetchFromApi(DateTime day) async {
    try {
      final uri = Uri.parse(
        'https://api.aladhan.com/v1/timingsByCity'
        '?city=$city&country=$country&method=$_method',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final timings = data['data']['timings'] as Map<String, dynamic>;
      final hijri = data['data']['date']['hijri'] as Map<String, dynamic>;
      final hijriMonth = hijri['month'] as Map<String, dynamic>;
      final times = <Prayer, DateTime>{
        Prayer.fajr: _parseTime(day, timings['Fajr'] as String),
        Prayer.dhuhr: _parseTime(day, timings['Dhuhr'] as String),
        Prayer.asr: _parseTime(day, timings['Asr'] as String),
        Prayer.maghrib: _parseTime(day, timings['Maghrib'] as String),
        Prayer.isha: _parseTime(day, timings['Isha'] as String),
      };
      final hijriDate =
          '${hijri['day']} ${hijriMonth['en']} ${hijri['year']} AH';
      return PrayerDay(
        date: day,
        times: times,
        hijriDate: hijriDate,
        source: 'Aladhan',
      );
    } catch (_) {
      return null;
    }
  }

  /// حساب محلي بنفس الطريقة (مصر) لإحداثيات المنصورة —
  /// يعمل بدون إنترنت. عام ليكون قابلًا للاختبار.
  static PrayerDay calculateLocally(DateTime day) {
    final params = CalculationMethod.egyptian.getParameters();
    final pt = PrayerTimes(
      Coordinates(mansouraLatitude, mansouraLongitude), // المنصورة
      DateComponents(day.year, day.month, day.day),
      params,
    );
    final hijri = HijriCalendar.fromDate(day);
    return PrayerDay(
      date: day,
      times: {
        Prayer.fajr: pt.fajr,
        Prayer.dhuhr: pt.dhuhr,
        Prayer.asr: pt.asr,
        Prayer.maghrib: pt.maghrib,
        Prayer.isha: pt.isha,
      },
      hijriDate: '${hijri.toFormat('dd MMMM yyyy')} AH',
      source: 'Local calculation',
    );
  }

  static DateTime _parseTime(DateTime day, String hhmm) {
    // قد تأتي بصيغة "05:05 (EET)" — نأخذ أول 5 أحرف فقط.
    final clean = hhmm.substring(0, 5);
    final parts = clean.split(':');
    return DateTime(
      day.year,
      day.month,
      day.day,
      int.parse(parts[0]),
      int.parse(parts[1]),
    );
  }

  Future<PrayerDay?> _readCache(DateTime day) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_cachePrefix${_key(day)}');
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final times = <Prayer, DateTime>{};
      for (final p in Prayer.values) {
        final v = json[p.key] as String?;
        if (v == null) return null;
        times[p] = DateTime.parse(v);
      }
      return PrayerDay(
        date: day,
        times: times,
        hijriDate: json['hijriDate'] as String? ?? '',
        source: json['source'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(DateTime day, PrayerDay prayerDay) async {
    final prefs = await SharedPreferences.getInstance();
    final json = <String, dynamic>{
      'hijriDate': prayerDay.hijriDate,
      'source': prayerDay.source,
    };
    for (final p in Prayer.values) {
      json[p.key] = prayerDay.times[p]!.toIso8601String();
    }
    await prefs.setString(
      '$_cachePrefix${_key(day)}',
      jsonEncode(json),
    );
  }

  static String _key(DateTime day) =>
      '${day.year}-${day.month.toString().padLeft(2, '0')}'
      '-${day.day.toString().padLeft(2, '0')}';
}
