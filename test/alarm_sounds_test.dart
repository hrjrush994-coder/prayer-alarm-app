import 'package:flutter_test/flutter_test.dart';
import 'package:prayer_alarm/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Alarm sounds — system default only (v1.0.5)', () {
    test('only the default sound is offered', () {
      expect(SettingsService.soundOptions, [
        ('default', 'الصوت الافتراضي للآيفون'),
      ]);
      expect(SettingsService.soundOptions.length, 1);
    });

    test('default sound maps to the system sound in both paths', () {
      expect(SettingsService.alarmKitSoundName('default'), isNull);
      expect(SettingsService.notificationSoundFile('default'), isNull);
    });

    test('legacy custom sound values also map to the system sound', () {
      // دفاعًا ضد أي قيمة قديمة تتسرب من مكان ما بعد حذف ملفات wav.
      for (final legacy in ['alarm', 'chime', 'beep', 'gentle']) {
        expect(SettingsService.alarmKitSoundName(legacy), isNull);
        expect(SettingsService.notificationSoundFile(legacy), isNull);
      }
    });

    test('load() migrates a stored custom sound to the default', () async {
      SharedPreferences.setMockInitialValues({'sound': 'alarm'});
      final settings = SettingsService();
      await settings.load();
      expect(settings.sound, 'default');
      // والمهاجَر يُحفظ حتى لا يُعاد قراءته.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('sound'), 'default');
    });

    test('load() migrates every legacy custom sound', () async {
      for (final legacy in ['chime', 'beep', 'gentle']) {
        SharedPreferences.setMockInitialValues({'sound': legacy});
        final settings = SettingsService();
        await settings.load();
        expect(settings.sound, 'default');
      }
    });

    test('load() keeps the default when already stored', () async {
      SharedPreferences.setMockInitialValues({'sound': 'default'});
      final settings = SettingsService();
      await settings.load();
      expect(settings.sound, 'default');
    });
  });
}
