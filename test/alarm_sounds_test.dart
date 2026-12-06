import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prayer_alarm/services/settings_service.dart';

/// محلل RIFF بسيط (Dart خالص) لقراءة رأس ملف WAV دون اعتماديات.
class _WavInfo {
  _WavInfo({
    required this.audioFormat,
    required this.channels,
    required this.sampleRate,
    required this.bitsPerSample,
    required this.dataSize,
  });

  final int audioFormat;
  final int channels;
  final int sampleRate;
  final int bitsPerSample;
  final int dataSize;

  double get durationSeconds =>
      dataSize / (sampleRate * channels * bitsPerSample / 8);
}

_WavInfo _parseWav(Uint8List bytes) {
  String tag(int offset) => String.fromCharCodes(bytes.sublist(offset, offset + 4));
  int u16(int offset) => ByteData.sublistView(bytes, offset, offset + 2).getUint16(0, Endian.little);
  int u32(int offset) => ByteData.sublistView(bytes, offset, offset + 4).getUint32(0, Endian.little);

  if (tag(0) != 'RIFF' || tag(8) != 'WAVE') {
    throw StateError('not a RIFF/WAVE file');
  }
  var offset = 12;
  int? audioFormat, channels, sampleRate, bitsPerSample, dataSize;
  while (offset + 8 <= bytes.length) {
    final id = tag(offset);
    final size = u32(offset + 4);
    if (id == 'fmt ') {
      audioFormat = u16(offset + 8);
      channels = u16(offset + 10);
      sampleRate = u32(offset + 12);
      bitsPerSample = u16(offset + 22);
    } else if (id == 'data') {
      dataSize = size;
    }
    offset += 8 + size + (size % 2);
  }
  if (audioFormat == null ||
      channels == null ||
      sampleRate == null ||
      bitsPerSample == null ||
      dataSize == null) {
    throw StateError('missing fmt or data chunk');
  }
  return _WavInfo(
    audioFormat: audioFormat,
    channels: channels,
    sampleRate: sampleRate,
    bitsPerSample: bitsPerSample,
    dataSize: dataSize,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Alarm sound files (AlarmKit + notifications)', () {
    for (final (value, _) in SettingsService.soundOptions) {
      if (value == 'default') continue;
      test('$value.wav is a valid WAV under 30 seconds', () async {
        final data = await rootBundle.load('assets/sounds/$value.wav');
        final info = _parseWav(data.buffer.asUint8List());
        // PCM خطي — الصيغة الوحيدة المقبولة لأصوات المنبهات.
        expect(info.audioFormat, 1);
        expect(info.channels, 1);
        expect(info.sampleRate, 44100);
        expect(info.bitsPerSample, 16);
        // AlarmKit يرفض الأصوات الأطول من 30 ثانية؛ صوت الرنين
        // ~29 ثانية ليرنّ طويلًا بما يكفي.
        expect(info.durationSeconds, greaterThan(20));
        expect(info.durationSeconds, lessThan(30));
        // اسم الصوت في المسارين: AlarmKit بدون امتداد، والإشعارات
        // باسم الملف الكامل.
        expect(SettingsService.alarmKitSoundName(value), value);
        expect(SettingsService.notificationSoundFile(value), '$value.wav');
      });
    }

    test('default sound maps to the system sound in both paths', () {
      expect(SettingsService.alarmKitSoundName('default'), isNull);
      expect(SettingsService.notificationSoundFile('default'), isNull);
    });
  });
}
