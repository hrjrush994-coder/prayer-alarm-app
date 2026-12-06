import 'package:flutter/material.dart';

import '../models/prayer.dart';
import '../services/settings_service.dart';

const _green = Color(0xFF0B6B4F);
const _greenDark = Color(0xFF084E3A);

/// شاشة الإعدادات: عدد المنبهات قبل كل صلاة، صوت المنبه، مدة الغفوة.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.settings,
    required this.onChanged,
  });

  final SettingsService settings;
  final VoidCallback onChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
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
          RadioGroup<String>(
            groupValue: widget.settings.sound,
            onChanged: (v) async {
              if (v == null) return;
              await widget.settings.setSound(v);
              setState(() {});
              widget.onChanged();
            },
            child: const Column(
              children: [
                RadioListTile<String>(
                  title: Text('صوت منبه مخصص'),
                  value: 'alarm',
                  activeColor: _green,
                ),
                RadioListTile<String>(
                  title: Text('الصوت الافتراضي للآيفون'),
                  value: 'default',
                  activeColor: _green,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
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
                  await widget.settings.setSnoozeMinutes(m);
                  setState(() {});
                  widget.onChanged();
                },
              );
            }).toList(),
          ),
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
