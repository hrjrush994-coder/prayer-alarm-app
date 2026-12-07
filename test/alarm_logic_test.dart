import 'package:flutter_test/flutter_test.dart';
import 'package:prayer_alarm/models/prayer.dart';

void main() {
  group('AlarmLogic.alarmTimesFor', () {
    test('5 alarms before Dhuhr 12:00 are 11:55..11:59', () {
      final prayerTime = DateTime(2026, 12, 6, 12, 0);
      final times = AlarmLogic.alarmTimesFor(prayerTime, 5);
      expect(times.length, 5);
      expect(times.first, DateTime(2026, 12, 6, 11, 55));
      expect(times.last, DateTime(2026, 12, 6, 11, 59));
      // منبه كل دقيقة، متتالية.
      for (var i = 1; i < times.length; i++) {
        expect(times[i].difference(times[i - 1]), const Duration(minutes: 1));
      }
    });

    test('1 alarm is exactly one minute before prayer', () {
      final prayerTime = DateTime(2026, 12, 6, 15, 15);
      final times = AlarmLogic.alarmTimesFor(prayerTime, 1);
      expect(times, [DateTime(2026, 12, 6, 15, 14)]);
    });

    test('10 alarms end one minute before prayer', () {
      final prayerTime = DateTime(2026, 12, 6, 5, 5);
      final times = AlarmLogic.alarmTimesFor(prayerTime, 10);
      expect(times.length, 10);
      expect(times.first, DateTime(2026, 12, 6, 4, 55));
      expect(times.last, DateTime(2026, 12, 6, 5, 4));
    });

    test('count is clamped to 1..20', () {
      final prayerTime = DateTime(2026, 12, 6, 12, 0);
      expect(AlarmLogic.alarmTimesFor(prayerTime, 0).length, 1);
      expect(AlarmLogic.alarmTimesFor(prayerTime, 99).length, 20);
    });
  });

  group('AlarmLogic.nextPrayer', () {
    final times = <Prayer, DateTime>{
      Prayer.fajr: DateTime(2026, 12, 6, 5, 5),
      Prayer.dhuhr: DateTime(2026, 12, 6, 11, 46),
      Prayer.asr: DateTime(2026, 12, 6, 14, 36),
      Prayer.maghrib: DateTime(2026, 12, 6, 16, 55),
      Prayer.isha: DateTime(2026, 12, 6, 18, 17),
    };

    test('before Fajr the next prayer is Fajr', () {
      expect(
        AlarmLogic.nextPrayer(times, DateTime(2026, 12, 6, 4, 0)),
        Prayer.fajr,
      );
    });

    test('between Dhuhr and Asr the next prayer is Asr', () {
      expect(
        AlarmLogic.nextPrayer(times, DateTime(2026, 12, 6, 12, 30)),
        Prayer.asr,
      );
    });

    test('after Isha there is no next prayer today', () {
      expect(
        AlarmLogic.nextPrayer(times, DateTime(2026, 12, 6, 19, 0)),
        isNull,
      );
    });
  });

  group('AlarmLogic.formatCountdown', () {
    test('2 hours 10 minutes', () {
      expect(
        AlarmLogic.formatCountdown(const Duration(hours: 2, minutes: 10)),
        '2 hours and 10 minutes left',
      );
    });

    test('45 minutes', () {
      expect(
        AlarmLogic.formatCountdown(const Duration(minutes: 45)),
        '45 minutes left',
      );
    });
  });
}
