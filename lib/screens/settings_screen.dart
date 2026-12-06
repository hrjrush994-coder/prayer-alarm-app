import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../models/prayer.dart';
import '../services/notification_service.dart';
import '../services/settings_service.dart';

const _green = Color(0xFF0B6B4F);
const _greenDark = Color(0xFF084E3A);

/// شاشة الإعدادات: عدد المنبهات قبل كل صلاة، صوت المنبه (مع معاينة)،
/// مدة الغفوة (مقترحة أو يدوية 1–60 دقيقة)، وتجربة المنبه.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.settings,
    required this.onChanged,
    this.notifications,
  });

  final SettingsService settings;
  final VoidCallback onChanged;

  /// خدمة الإشعارات (لزر تجربة المنبه). إن لم تُمرَّر، يُخفى الزرار.
  final NotificationService? notifications;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _player = AudioPlayer();
  final _snoozeController = TextEditingController();
  final _snoozeFocus = FocusNode();
  String? _playingSound;
  String? _snoozeError;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    _snoozeController.text = '${widget.settings.snoozeMinutes}';
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playingSound = null);
    });
  }

  @override
  void dispose() {
    _player.dispose();
    _snoozeController.dispose();
    _snoozeFocus.dispose();
    super.dispose();
  }

  /// معاينة صوت: الضغط على أي صوت يشغّله فورًا قبل اختياره.
  Future<void> _previewSound(String value) async {
    if (value == 'default') {
      // الصوت الافتراضي للنظام لا يمكن تشغيله من التطبيق؛
      // نوضح ذلك بدلًا من الصمت.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('هذا هو صوت الإشعارات الافتراضي للآيفون'),
        ),
      );
      return;
    }
    try {
      await _player.stop();
      setState(() => _playingSound = value);
      await _player.play(AssetSource('sounds/$value.wav'));
    } catch (_) {
      if (mounted) setState(() => _playingSound = null);
    }
  }

  Future<void> _applySnoozeText() async {
    final parsed = SettingsService.parseSnoozeMinutes(_snoozeController.text);
    if (parsed == null) {
      setState(() {
        _snoozeError = 'اكتب عدد دقائق صحيحًا بين 1 و60';
      });
      return;
    }
    setState(() => _snoozeError = null);
    await widget.settings.setSnoozeMinutes(parsed);
    setState(() {});
    widget.onChanged();
  }

  Future<void> _stepSnooze(int delta) async {
    final next = (widget.settings.snoozeMinutes + delta).clamp(
      SettingsService.minSnoozeMinutes,
      SettingsService.maxSnoozeMinutes,
    );
    _snoozeController.text = '$next';
    setState(() => _snoozeError = null);
    await widget.settings.setSnoozeMinutes(next);
    setState(() {});
    widget.onChanged();
  }

  /// تجربة المنبه: عدّ تنازلي 5 ثوانٍ ثم منبه تجريبي حقيقي
  /// بالصوت المختار وزرّي غفوة/إغلاق.
  Future<void> _testAlarm() async {
    final notifications = widget.notifications;
    if (notifications == null || _testing) return;
    final granted = await notifications.requestPermissions();
    if (!mounted) return;
    if (!granted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('فعّل الإشعارات من إعدادات الآيفون أولًا'),
        ),
      );
      return;
    }
    setState(() => _testing = true);
    var remaining = 5;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Timer(const Duration(seconds: 1), () {
              if (!dialogContext.mounted) return;
              if (remaining <= 1) {
                Navigator.of(dialogContext).pop();
              } else {
                setDialogState(() => remaining--);
              }
            });
            return AlertDialog(
              title: const Text('تجربة المنبه', textAlign: TextAlign.center),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$remaining',
                    style: const TextStyle(
                      fontSize: 64,
                      fontWeight: FontWeight.bold,
                      color: _green,
                    ),
                  ),
                  const Text(
                    'سيرنّ المنبه التجريبي الآن بالصوت المختار',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    await notifications.scheduleTestAlarm(widget.settings);
    if (!mounted) return;
    setState(() => _testing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم إرسال المنبه التجريبي — اسمع الصوت وجرّب الغفوة'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        title: const Text('إعدادات المنبهات'),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'عدد المنبهات قبل كل صلاة',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: _greenDark,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'منبه كل دقيقة حتى وقت الصلاة. مثال: 5 منبهات قبل الظهر '
            '12:00 ← 11:55، 11:56، 11:57، 11:58، 11:59.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 12),
          ...Prayer.values.map(_countRow),
          const SizedBox(height: 24),
          const Text(
            'صوت المنبه',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: _greenDark,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'اضغط على أي صوت لسماعه قبل اختياره.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 8),
          RadioGroup<String>(
            groupValue: widget.settings.sound,
            onChanged: (v) async {
              if (v == null) return;
              await widget.settings.setSound(v);
              setState(() {});
              widget.onChanged();
            },
            child: Column(
              children: SettingsService.soundOptions.map(_soundRow).toList(),
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'مدة الغفوة',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: _greenDark,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [5, 10, 15].map((m) {
              final selected = widget.settings.snoozeMinutes == m;
              return ChoiceChip(
                label: Text('$m دقائق'),
                selected: selected,
                selectedColor: _green,
                labelStyle: TextStyle(
                  color: selected ? Colors.white : _greenDark,
                ),
                onSelected: (_) async {
                  _snoozeController.text = '$m';
                  setState(() => _snoozeError = null);
                  await widget.settings.setSnoozeMinutes(m);
                  setState(() {});
                  widget.onChanged();
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          const Text(
            'أو اكتب المدة بنفسك (من 1 إلى 60 دقيقة):',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.remove_circle_outline, color: _green),
                tooltip: 'دقيقة أقل',
                onPressed: widget.settings.snoozeMinutes >
                        SettingsService.minSnoozeMinutes
                    ? () => _stepSnooze(-1)
                    : null,
              ),
              Expanded(
                child: TextField(
                  controller: _snoozeController,
                  focusNode: _snoozeFocus,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: _greenDark,
                  ),
                  decoration: InputDecoration(
                    suffixText: 'دقيقة',
                    errorText: _snoozeError,
                    border: const OutlineInputBorder(),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  onSubmitted: (_) => _applySnoozeText(),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_circle_outline, color: _green),
                tooltip: 'دقيقة أكثر',
                onPressed: widget.settings.snoozeMinutes <
                        SettingsService.maxSnoozeMinutes
                    ? () => _stepSnooze(1)
                    : null,
              ),
              const SizedBox(width: 4),
              ElevatedButton(
                onPressed: _applySnoozeText,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                ),
                child: const Text('تطبيق'),
              ),
            ],
          ),
          if (widget.notifications != null) ...[
            const SizedBox(height: 28),
            const Text(
              'تجربة المنبه',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: _greenDark,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'جرّب بنفسك: عدّ تنازلي 5 ثوانٍ ثم يرنّ منبه تجريبي حقيقي '
              'بالصوت المختار، مع زرّي غفوة وإغلاق، للتأكد أن المنبهات '
              'تعمل قبل وقت الصلاة.',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _testing ? null : _testAlarm,
                icon: _testing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.5,
                        ),
                      )
                    : const Icon(Icons.alarm_on, size: 24),
                label: Text(
                  _testing ? 'جارٍ تجهيز المنبه التجريبي…' : 'جرّب المنبه',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _gold,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(26),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 24),
          const Text(
            'ملاحظة: نظام iOS يسمح بحد أقصى 64 إشعارًا معلّقًا لكل تطبيق، '
            'لذلك تُجدول المنبهات ليومين فقط في كل مرة. افتح التطبيق مرة '
            'يوميًا لتجديدها.',
            style: TextStyle(color: Colors.grey, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _soundRow((String, String) option) {
    final (value, label) = option;
    final selected = widget.settings.sound == value;
    final playing = _playingSound == value;
    return Card(
      color: selected ? const Color(0xFFE6F2EC) : null,
      child: ListTile(
        leading: Icon(
          playing ? Icons.volume_up : Icons.play_circle_outline,
          color: _green,
        ),
        title: Text(
          label,
          style: TextStyle(
            fontWeight: selected ? FontWeight.bold : FontWeight.normal,
            color: _greenDark,
          ),
        ),
        subtitle: playing ? const Text('يُشغَّل الآن…') : null,
        trailing: Radio<String>(
          value: value,
          activeColor: _green,
        ),
        onTap: () => _previewSound(value),
      ),
    );
  }

  Widget _countRow(Prayer prayer) {
    final count = widget.settings.counts[prayer]!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                prayer.arabicName,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: _greenDark,
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.remove_circle_outline, color: _green),
              onPressed: count > 1
                  ? () async {
                      await widget.settings.setCount(prayer, count - 1);
                      setState(() {});
                      widget.onChanged();
                    }
                  : null,
            ),
            Text(
              '$count',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.add_circle_outline, color: _green),
              onPressed: count < 10
                  ? () async {
                      await widget.settings.setCount(prayer, count + 1);
                      setState(() {});
                      widget.onChanged();
                    }
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

const _gold = Color(0xFFC9A227);
