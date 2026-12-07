/// الصلوات الخمس (بدون الشروق — لا منبه له).
enum Prayer { fajr, dhuhr, asr, maghrib, isha }

extension PrayerInfo on Prayer {
  String get englishName {
    switch (this) {
      case Prayer.fajr:
        return 'Fajr';
      case Prayer.dhuhr:
        return 'Dhuhr';
      case Prayer.asr:
        return 'Asr';
      case Prayer.maghrib:
        return 'Maghrib';
      case Prayer.isha:
        return 'Isha';
    }
  }

  /// مفتاح التخزين.
  String get key => name;
}

/// مواقيت يوم كامل.
class PrayerDay {
  PrayerDay({
    required this.date,
    required this.times,
    required this.hijriDate,
    required this.source,
  });

  /// التاريخ الميلادي (منتصف الليل).
  final DateTime date;

  /// وقت كل صلاة في هذا اليوم.
  final Map<Prayer, DateTime> times;

  /// التاريخ الهجري بصيغة عربية، مثال: "٢٦ جمادى الآخرة ١٤٤٨ هـ".
  final String hijriDate;

  /// مصدر المواقيت: "Aladhan" أو "حساب محلي".
  final String source;
}

/// منطق المنبهات — دوال خالصة (pure) قابلة للاختبار بدون أي اعتماديات.
class AlarmLogic {
  /// أقل وأقصى عدد منبهات قبل كل صلاة.
  static const int minAlarmsPerPrayer = 1;
  static const int maxAlarmsPerPrayer = 20;

  /// يولّد أوقات المنبهات قبل الصلاة: منبه كل دقيقة حتى وقت الصلاة.
  ///
  /// مثال: صلاة الظهر 12:00 وعدد 5 ←
  /// [11:55، 11:56، 11:57، 11:58، 11:59].
  static List<DateTime> alarmTimesFor(DateTime prayerTime, int count) {
    final safeCount =
        count.clamp(minAlarmsPerPrayer, maxAlarmsPerPrayer);
    return List<DateTime>.generate(
      safeCount,
      (i) => prayerTime.subtract(Duration(minutes: safeCount - i)),
    );
  }

  /// عدد الدقائق المتبقية على الصلاة من وقت منبه معيّن.
  static int minutesBefore(DateTime prayerTime, DateTime alarmTime) =>
      prayerTime.difference(alarmTime).inMinutes;

  /// الصلاة القادمة بعد [now]، أو null إذا انتهت صلوات اليوم.
  static Prayer? nextPrayer(Map<Prayer, DateTime> times, DateTime now) {
    for (final prayer in Prayer.values) {
      final t = times[prayer];
      if (t != null && t.isAfter(now)) return prayer;
    }
    return null;
  }

  /// تنسيق العد التنازلي بالعربية، مثال: "باقي ساعتين و10 دقايق".
  static String formatCountdown(Duration remaining) {
    if (remaining.isNegative) return "It's time to pray";
    final totalMinutes = remaining.inMinutes;
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (hours == 0) {
      return '${_englishMinutes(minutes)} left';
    }
    return '${_englishHours(hours)} and ${_englishMinutes(minutes)} left';
  }

  static String _englishHours(int h) {
    if (h == 1) return '1 hour';
    if (h == 2) return '2 hours';
    if (h >= 3 && h <= 10) return '$h hours';
    return '$h hours';
  }

  static String _englishMinutes(int m) {
    if (m == 0) return '0 minutes';
    if (m == 1) return '1 minute';
    if (m == 2) return '2 minutes';
    if (m >= 3 && m <= 10) return '$m minutes';
    return '$m minutes';
  }

  /// تنسيق وقت بصيغة 12 ساعة عربية، مثال: "3:15 م".
  static String formatTime(DateTime t) {
    final hour12 = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final period = t.hour < 12 ? 'AM' : 'PM';
    final mm = t.minute.toString().padLeft(2, '0');
    return '$hour12:$mm $period';
  }
}
