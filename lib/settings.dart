import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backup.dart';
import 'prayer_logic.dart';
import 'reminders.dart';
import 'theme.dart';

// onChanged runs when the widget or the ticks need to be drawn again
Future<void> openSettings(
  BuildContext context,
  SharedPreferences prefs,
  VoidCallback onChanged,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => SettingsSheet(prefs: prefs, onChanged: onChanged),
  );
}

class SettingsSheet extends StatefulWidget {
  const SettingsSheet({
    super.key,
    required this.prefs,
    required this.onChanged,
  });
  final SharedPreferences prefs;
  final VoidCallback onChanged;

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  SharedPreferences get p => widget.prefs;

  static const _labels = [
    'Fajr',
    'Dhuhr',
    'Asr',
    'Maghrib',
    'Isha',
    'Jumma (Friday)',
  ];

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final days = catchUpDays(p);

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: c.text,
        ),
      ),
    );
    Widget note(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(text, style: TextStyle(fontSize: 13, color: c.subtle)),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Settings',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: c.text,
            ),
          ),
          heading('Reminders'),
          note(
            'Notify is a simple notification. $shortAzaanSeconds sec plays the start '
            'of the azaan, and Full plays all of it.',
          ),
          for (final i in const [0, 1, 5, 2, 3, 4]) ...[
            Text(_labels[i], style: TextStyle(fontSize: 15, color: c.text)),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  _option(modeOff, 'Off'),
                  _option(modeNotification, 'Notify'),
                  _option(modeShort, '$shortAzaanSeconds sec'),
                  _option(modeAzaan, 'Full'),
                ],
                selected: {reminderMode(p, i)},
                onSelectionChanged: (s) async {
                  await saveReminderMode(p, i, s.first);
                  if (mounted) setState(() {});
                  scheduleReminders(p);
                },
              ),
            ),
            const SizedBox(height: 14),
          ],
          heading('Azaan voice'),
          RadioGroup<String>(
            groupValue: azaanVoice(p),
            onChanged: (id) async {
              if (id == null) return;
              await saveAzaanVoice(p, id);
              if (mounted) setState(() {});
              scheduleReminders(p);
            },
            child: Column(
              children: [
                for (final o in azaanOptions)
                  RadioListTile<String>(
                    value: o.id,
                    title: Text(o.name),
                    contentPadding: EdgeInsets.zero,
                  ),
              ],
            ),
          ),
          note('A test plays after 5 seconds.'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () => sendTestReminder(p, modeNotification),
                child: const Text('Test notify'),
              ),
              OutlinedButton(
                onPressed: () => sendTestReminder(p, modeShort),
                child: Text('Test $shortAzaanSeconds sec'),
              ),
              OutlinedButton(
                onPressed: () => sendTestReminder(p, modeAzaan),
                child: const Text('Test full'),
              ),
            ],
          ),
          heading('Missed prayers on the widget'),
          note(
            days == 0
                ? 'The widget only shows today.'
                : 'When nothing is left to tick today, the widget shows days with '
                      'missed prayers from the last $days days.',
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final choice in catchUpChoices)
                ChoiceChip(
                  label: Text(choice == 0 ? 'Today only' : '$choice days'),
                  selected: days == choice,
                  showCheckmark: false,
                  selectedColor: c.accent,
                  backgroundColor: c.card,
                  side: BorderSide(
                    color: days == choice ? c.accent : c.line,
                    width: 1.5,
                  ),
                  labelStyle: TextStyle(
                    color: days == choice ? c.onAccent : c.text,
                  ),
                  onSelected: (_) async {
                    await saveCatchUpDays(p, choice);
                    if (mounted) setState(() {});
                    widget.onChanged();
                  },
                ),
            ],
          ),
          heading('Backup'),
          note(
            'Save your prayer history to a file, for example in Google Drive. '
            'Restoring adds the saved ticks and never removes any.',
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: _save,
                child: const Text('Save backup'),
              ),
              OutlinedButton(onPressed: _restore, child: const Text('Restore')),
            ],
          ),
        ],
      ),
    );
  }

  ButtonSegment<int> _option(int value, String label) => ButtonSegment(
    value: value,
    label: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
  );

  // ---------- backup ----------
  Future<void> _message(String title, String text) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    try {
      if (!await saveBackupFile(p)) return;
    } catch (e) {
      debugPrint('Backup failed: $e');
      await _message(
        'Backup not saved',
        'The file could not be written. Please try another folder.',
      );
      return;
    }
    await _message(
      'Backup saved',
      '${savedDays(p).length} days were saved to the file.',
    );
  }

  Future<void> _restore() async {
    final Map<String, String>? days;
    try {
      days = await pickBackupFile();
    } catch (e) {
      debugPrint('Restore failed: $e');
      await _message(
        'Nothing was restored',
        'This file is not a Prayer Tracker backup, or it could not be read.',
      );
      return;
    }
    if (days == null || !mounted) return;
    final count = days.length;
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Restore this backup?'),
        content: Text(
          'It has $count days. Its ticks are added to yours, and nothing is removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await mergeDays(p, days);
    widget.onChanged();
    await _message('Restored', 'Your history is up to date.');
  }
}
