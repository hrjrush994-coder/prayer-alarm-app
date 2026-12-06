import 'package:adhan/adhan.dart' hide Prayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:prayer_alarm/models/prayer.dart';
import 'package:prayer_alarm/services/prayer_times_service.dart';
import 'package:prayer_alarm/services/settings_service.dart';

void main() {
  group('Mansoura prayer times', () {
    test('city and coordinates are Mansoura, not Cairo', () {
      expect(PrayerTimesService.city, 'Mansoura');
      expect(PrayerTimesService.cityArabic, 'المنصورة');
      expect(PrayerTimesService.country, 'Egypt');
      expect(PrayerTimesService.mansouraLatitude, 31.0409);
      expect(PrayerTimesService.mansouraLongitude, 31.3807);
      // ليست إحداثيات القاهرة (30.0444, 31.2357).
      expect(PrayerTimesService.mansouraLatitude, isNot(30.0444));
      expect(PrayerTimesService.mansouraLongitude, isNot(31.2357));
    });

    test('local calculation returns the five prayers in order', () {
      final day = PrayerTimesService.calculateLocally(DateTime(2026, 12, 6));
      final times = day.times;
      expect(times.keys, containsAll(Prayer.values));
      expect(times[Prayer.fajr]!.isBefore(times[Prayer.dhuhr]!), isTrue);
      expect(times[Prayer.dhuhr]!.isBefore(times[Prayer.asr]!), isTrue);
      expect(times[Prayer.asr]!.isBefore(times[Prayer.maghrib]!), isTrue);
      expect(times[Prayer.maghrib]!.isBefore(times[Prayer.isha]!), isTrue);
      // كل الصلوات في نفس اليوم المطلوب.
      for (final t in times.values) {
        expect(t.day, 6);
        expect(t.month, 12);
        expect(t.year, 2026);
      }
    });

    test('Mansoura times differ slightly from Cairo times', () {
      final day = DateTime(2026, 12, 6);
      final mansoura = PrayerTimesService.calculateLocally(day);
      final cairoParams = CalculationMethod.egyptian.getParameters();
      final cairo = PrayerTimes(
        Coordinates(30.0444, 31.2357),
        DateComponents(day.year, day.month, day.day),
        cairoParams,
      );
      final cairoMap = <Prayer, DateTime>{
        Prayer.fajr: cairo.fajr,
        Prayer.dhuhr: cairo.dhuhr,
        Prayer.asr: cairo.asr,
        Prayer.maghrib: cairo.maghrib,
        Prayer.isha: cairo.isha,
      };
      // الإحداثيات مختلفة فعلًا فتؤثر في النتيجة: فرق صغير (دقائق)
      // وليس صفرًا، وليس فرقًا كبيرًا يدل على خطأ في الإحداثيات.
      var anyDiffers = false;
      for (final p in Prayer.values) {
        final diff =
            mansoura.times[p]!.difference(cairoMap[p]!).inMinutes.abs();
        expect(diff, lessThanOrEqualTo(5));
        if (diff > 0) anyDiffers = true;
      }
      expect(anyDiffers, isTrue);
    });
  });

  group('Snooze duration parsing (1..60 minutes)', () {
    test('valid values parse as-is', () {
      expect(SettingsService.parseSnoozeMinutes('1'), 1);
      expect(SettingsService.parseSnoozeMinutes('5'), 5);
      expect(SettingsService.parseSnoozeMinutes('60'), 60);
      expect(SettingsService.parseSnoozeMinutes('  10  '), 10);
    });

    test('out-of-range values are rejected', () {
      expect(SettingsService.parseSnoozeMinutes('0'), isNull);
      expect(SettingsService.parseSnoozeMinutes('61'), isNull);
      expect(SettingsService.parseSnoozeMinutes('120'), isNull);
      expect(SettingsService.parseSnoozeMinutes('-5'), isNull);
    });

    test('non-numeric input is rejected', () {
      expect(SettingsService.parseSnoozeMinutes(''), isNull);
      expect(SettingsService.parseSnoozeMinutes('abc'), isNull);
      expect(SettingsService.parseSnoozeMinutes('5.5'), isNull);
      expect(SettingsService.parseSnoozeMinutes('خمسة'), isNull);
    });

    test('isValidSnoozeMinutes bounds are 1 and 60', () {
      expect(SettingsService.isValidSnoozeMinutes(0), isFalse);
      expect(SettingsService.isValidSnoozeMinutes(1), isTrue);
      expect(SettingsService.isValidSnoozeMinutes(60), isTrue);
      expect(SettingsService.isValidSnoozeMinutes(61), isFalse);
    });

    test('notification sound file names', () {
      expect(SettingsService.notificationSoundFile('alarm'), 'alarm.wav');
      expect(SettingsService.notificationSoundFile('chime'), 'chime.wav');
      expect(SettingsService.notificationSoundFile('beep'), 'beep.wav');
      expect(SettingsService.notificationSoundFile('gentle'), 'gentle.wav');
      expect(SettingsService.notificationSoundFile('default'), isNull);
      expect(SettingsService.soundOptions.length, 5);
    });
  });
}
