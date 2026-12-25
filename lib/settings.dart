import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backup.dart';
import 'name.dart';
import 'prayer_logic.dart';
import 'reminders.dart';
import 'theme.dart';

// onChanged runs when the widget or the ticks need to be drawn again
Future<void> openSettings(
  BuildContext context,
  SharedPreferences prefs,
  VoidCallback onChanged,
) => Navigator.push(
  context,
  MaterialPageRoute<void>(
    builder: (_) => SettingsPage(prefs: prefs, onChanged: onChanged),
  ),
);

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.prefs, required this.onChanged});
  final SharedPreferences prefs;
  final VoidCallback onChanged;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  SharedPreferences get p => widget.prefs;

  // In the order of the day. The number is where the choice is saved.
  static const _prayers = [
    (0, 'Fajr', Icons.wb_twilight),
    (1, 'Dhuhr', Icons.wb_sunny_outlined),
    (5, 'Jumma', Icons.groups_outlined),
    (2, 'Asr', Icons.light_mode_outlined),
    (3, 'Maghrib', Icons.nights_stay_outlined),
    (4, 'Isha', Icons.bedtime_outlined),
  ];

  static const _modes = [
    (modeOff, 'Off', 'No reminder'),
    (modeNotification, 'Notification', 'A simple message'),
    (modeShort, 'Short azaan', 'The first $shortAzaanSeconds seconds'),
    (modeAzaan, 'Full azaan', 'Plays all of it'),
  ];

  String _modeName(int mode) => _modes.firstWhere((m) => m.$1 == mode).$2;

  String _daysName(int days) =>
      days == 0 ? 'Today only' : 'The last $days days';

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        backgroundColor: c.background,
        foregroundColor: c.text,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _group(c, 'You', [
                    _row(
                      c,
                      Icons.person_outline,
                      userName(p),
                      note: 'Your name',
                      onTap: () async {
                        if (!await changeName(context, p)) return;
                        _refresh();
                        widget.onChanged();
                      },
                    ),
                  ]),
                  _group(c, 'Reminders', [
                    for (final (i, name, icon) in _prayers)
                      _row(
                        c,
                        icon,
                        name,
                        value: _modeName(reminderMode(p, i)),
                        strong: reminderMode(p, i) != modeOff,
                        onTap: () => _chooseReminder(i, name),
                      ),
                  ]),
                  _group(c, 'Sound and widget', [
                    _row(
                      c,
                      Icons.volume_up_outlined,
                      'Azaan voice',
                      note: azaanOptions
                          .firstWhere((o) => o.id == azaanVoice(p))
                          .name,
                      onTap: _chooseVoice,
                    ),
                    _row(
                      c,
                      Icons.widgets_outlined,
                      'Missed prayers on the widget',
                      note: _daysName(catchUpDays(p)),
                      onTap: _chooseDays,
                    ),
                  ]),
                  _group(c, 'Your data', [
                    _row(
                      c,
                      Icons.save_alt,
                      'Save backup',
                      note: 'Keeps your prayer history in a file',
                      onTap: _save,
                    ),
                    _row(
                      c,
                      Icons.settings_backup_restore,
                      'Restore',
                      note: 'Adds saved ticks and never removes any',
                      onTap: _restore,
                    ),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  // ---------- building blocks ----------
  Widget _group(AppColors c, String title, List<Widget> rows) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: c.subtle,
            ),
          ),
        ),
      ),
      Material(
        color: c.card,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final (n, row) in rows.indexed) ...[
              if (n > 0) Divider(height: 1, indent: 56, color: c.line),
              row,
            ],
          ],
        ),
      ),
    ],
  );

  Widget _row(
    AppColors c,
    IconData icon,
    String title, {
    String? note,
    String? value,
    bool strong = false,
    required VoidCallback onTap,
  }) => ListTile(
    onTap: onTap,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
    leading: Icon(icon, color: c.accent),
    title: Text(title, style: TextStyle(fontSize: 16, color: c.text)),
    subtitle: note == null
        ? null
        : Text(note, style: TextStyle(fontSize: 13, color: c.subtle)),
    trailing: value == null
        ? null
        : ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: strong ? c.soft : null,
                border: strong ? null : Border.all(color: c.line),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: 1.3),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: strong ? c.text : c.subtle,
                ),
              ),
            ),
          ),
  );

  // ---------- choices ----------
  // Opens from the bottom. Picking a choice saves it and closes.
  Future<T?> _choose<T>(
    String title,
    T current,
    List<(T, String, String?)> choices, {
    List<Widget> Function(BuildContext sheet)? extra,
  }) {
    final c = AppColors.of(context);
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: c.text,
                  ),
                ),
              ),
              Material(
                color: c.card,
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final (value, name, note) in choices)
                      ListTile(
                        selected: value == current,
                        selectedTileColor: c.soft,
                        title: Text(
                          name,
                          style: TextStyle(fontSize: 16, color: c.text),
                        ),
                        subtitle: note == null
                            ? null
                            : Text(
                                note,
                                style: TextStyle(fontSize: 13, color: c.subtle),
                              ),
                        trailing: value == current
                            ? Icon(Icons.check_rounded, color: c.accent)
                            : null,
                        onTap: () => Navigator.pop(sheet, value),
                      ),
                  ],
                ),
              ),
              ...?extra?.call(sheet),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _chooseReminder(int i, String name) async {
    final now = reminderMode(p, i);
    var all = false;
    final mode = await _choose<int>(
      '$name reminder',
      now,
      _modes,
      extra: (sheet) => [
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (now != modeOff)
              OutlinedButton.icon(
                onPressed: () {
                  sendTestReminder(p, now);
                  Navigator.pop(sheet);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('The test arrives in 5 seconds.'),
                    ),
                  );
                },
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Test it'),
              ),
            OutlinedButton(
              onPressed: () {
                all = true;
                Navigator.pop(sheet, now);
              },
              child: Text('Use "${_modeName(now)}" for all'),
            ),
          ],
        ),
      ],
    );
    if (mode == null) return;
    for (final (n, _, _) in _prayers) {
      if (all || n == i) await saveReminderMode(p, n, mode);
    }
    _refresh();
    scheduleReminders(p);
  }

  Future<void> _chooseVoice() async {
    final id = await _choose<String>('Azaan voice', azaanVoice(p), [
      for (final o in azaanOptions) (o.id, o.name, null),
    ]);
    if (id == null) return;
    await saveAzaanVoice(p, id);
    _refresh();
    scheduleReminders(p);
  }

  Future<void> _chooseDays() async {
    final days = await _choose<int>(
      'Missed prayers on the widget',
      catchUpDays(p),
      [for (final d in catchUpChoices) (d, _daysName(d), null)],
    );
    if (days == null) return;
    await saveCatchUpDays(p, days);
    _refresh();
    widget.onChanged();
  }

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
