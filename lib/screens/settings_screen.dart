import 'dart:async';

import 'package:flutter/material.dart';

import '../models/prayer.dart';
import '../services/alarm_engine.dart';
import '../services/settings_service.dart';
import '../widgets/permission_warning_banner.dart';

const _green = Color(0xFF0B6B4F);
const _greenDark = Color(0xFF084E3A);

/// شاشة الإعدادات: عدد المنبهات قبل كل صلاة، صوت المنبه (الافتراضي
/// فقط)، مدة الغفوة (مقترحة أو يدوية 1–60 دقيقة)، وتجربة المنبه.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.settings,
    required this.onChanged,
    required this.engine,
  });

  final SettingsService settings;
  final VoidCallback onChanged;

  /// محرك المنبهات (لزر تجربة المنبه وحالة الإذن).
  final AlarmEngine engine;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  final _snoozeController = TextEditingController();
  final _snoozeFocus = FocusNode();
  String? _snoozeError;
  bool _testing = false;

  /// حالة إذن المنبهات (null = لم تُفحص بعد).
  EnginePermissionStatus? _permissionStatus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _snoozeController.text = '${widget.settings.snoozeMinutes}';
    _refreshPermissionStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _snoozeController.dispose();
    _snoozeFocus.dispose();
    super.dispose();
  }

  /// عند العودة من إعدادات الآيفون نعيد فحص الإذن.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshPermissionStatus();
    }
  }

  Future<void> _refreshPermissionStatus() async {
    final status = await widget.engine.checkPermissionStatus();
    if (!mounted) return;
    setState(() => _permissionStatus = status);
  }

  Future<void> _applySnoozeText() async {
    final parsed = SettingsService.parseSnoozeMinutes(_snoozeController.text);
    if (parsed == null) {
      setState(() {
        _snoozeError = 'Enter a whole number of minutes between 1 and 60';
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
  /// بالصوت الافتراضي للآيفون وزرّي غفوة/إغلاق.
  ///
  /// على iOS 26+ المنبه التجريبي منبه نظام حقيقي بشاشة القفل
  /// الكاملة؛ وبدون إذن منبهات لن يظهر أبدًا: إن لم يُطلب الإذن
  /// بعد نطلبه، وإن كان مرفوضًا نعرض زر فتح إعدادات الآيفون.
  Future<void> _testAlarm() async {
    if (_testing) return;
    final engine = widget.engine;
    final status = await engine.checkPermissionStatus();
    if (!mounted) return;
    setState(() => _permissionStatus = status);
    if (status.status == AlarmPermissionStatus.denied) {
      final viaAlarmKit = status.viaAlarmKit;
      final open = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            viaAlarmKit ? 'Alarms Are Off' : 'Notifications Are Off',
            textAlign: TextAlign.center,
          ),
          content: Text(
            viaAlarmKit
                ? 'System alarms are denied in iPhone Settings, so the test '
                    'alarm will not ring, and neither will any alarm. Open '
                    'iPhone Settings and turn on "Alarms" for this app.'
                : 'Notifications are denied in iPhone Settings, so the test '
                    'alarm will not ring, and neither will any alarm. Open '
                    'iPhone Settings and turn on notifications and sound for this app.',
            textAlign: TextAlign.center,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: _green,
                foregroundColor: Colors.white,
              ),
              child: const Text('Open iPhone Settings'),
            ),
          ],
        ),
      );
      if (open == true) await engine.openAppSettings();
      return;
    }
    if (status.status == AlarmPermissionStatus.notDetermined) {
      final granted = await engine.requestPermissions();
      if (!mounted) return;
      setState(
        () => _permissionStatus = EnginePermissionStatus(
          status: granted
              ? AlarmPermissionStatus.granted
              : AlarmPermissionStatus.denied,
          viaAlarmKit: status.viaAlarmKit,
        ),
      );
      if (!granted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              status.viaAlarmKit
                  ? 'Turn on alarms in iPhone Settings first'
                  : 'Turn on notifications in iPhone Settings first',
            ),
          ),
        );
        return;
      }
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
              title: const Text('Test Alarm', textAlign: TextAlign.center),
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
                    'The test alarm will now ring with the iPhone default sound',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    await widget.engine.scheduleTestAlarm(widget.settings);
    if (!mounted) return;
    setState(() => _testing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Test alarm sent — listen to the sound and try snoozing'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        title: const Text('Alarm Settings'),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_permissionStatus != null)
            PermissionWarningBanner(
              status: _permissionStatus!.status,
              viaAlarmKit: _permissionStatus!.viaAlarmKit,
              onRequestPermission: () async {
                final granted =
                    await widget.engine.requestPermissions();
                if (mounted) {
                  setState(
                    () => _permissionStatus = EnginePermissionStatus(
                      status: granted
                          ? AlarmPermissionStatus.granted
                          : AlarmPermissionStatus.denied,
                      viaAlarmKit: _permissionStatus!.viaAlarmKit,
                    ),
                  );
                }
              },
              onOpenSettings: () async {
                await widget.engine.openAppSettings();
              },
            ),
          if (_permissionStatus != null) const SizedBox(height: 16),
          const Text(
            'Number of alarms before each prayer',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: _greenDark,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'One alarm every minute until prayer time. Example: 5 alarms '
            'before Dhuhr at 12:00 → 11:55, 11:56, 11:57, 11:58, 11:59.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 12),
          ...Prayer.values.map(_countRow),
          const SizedBox(height: 24),
          const Text(
            'Alarm Sound',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: _greenDark,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'The alarm rings with the iPhone default sound.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 8),
          const Card(
            color: Color(0xFFE6F2EC),
            child: ListTile(
              leading: Icon(Icons.volume_up, color: _green),
              title: Text(
                'iPhone Default Sound',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: _greenDark,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _permissionStatus?.viaAlarmKit == true
                ? 'Note: system alarms ring even when the mute switch '
                    '(silent) is on.'
                : 'Note: if the mute switch (silent) is on, you will not hear '
                    'notification sounds — turn it off so the alarm rings.',
            style: const TextStyle(color: Colors.grey, fontSize: 13),
          ),
          const SizedBox(height: 24),
          const Text(
            'Snooze Duration',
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
                label: Text('$m minutes'),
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
            'Or type the duration yourself (1 to 60 minutes):',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.remove_circle_outline, color: _green),
                tooltip: 'One minute less',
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
                    suffixText: 'minute',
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
                tooltip: 'One minute more',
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
                child: const Text('Apply'),
              ),
            ],
          ),
          const SizedBox(height: 28),
          const Text(
            'Test Alarm',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: _greenDark,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Try it yourself: a 5-second countdown, then a real test alarm '
            'rings with the iPhone default sound, with Snooze and Stop buttons, '
            'to make sure alarms work before prayer time.',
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
                _testing ? 'Preparing test alarm…' : 'Try the Alarm',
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
          const SizedBox(height: 24),
          Text(
            _permissionStatus?.viaAlarmKit == true
                ? 'Note: system alarms have no 64 limit — all of today\'s and '
                    'tomorrow\'s alarms are scheduled. Open the app once a day to refresh them.'
                : 'Note: iOS allows at most 64 pending notifications per app, so '
                    'today\'s alarms are scheduled first, then tomorrow\'s with the '
                    'remaining slots. Open the app once a day to refresh them.',
            style: const TextStyle(color: Colors.grey, fontSize: 13),
          ),
        ],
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
                prayer.englishName,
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
              onPressed: count < AlarmLogic.maxAlarmsPerPrayer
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
