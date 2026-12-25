import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'prayer_logic.dart';

// The Android side (MainActivity.kt) opens the system's own file screens.
const _channel = MethodChannel('prayer_tracker/backup');

final _dayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _ticksPattern = RegExp(r'^[01]{5}$');

// Every saved day, as "2026-12-24" -> "11010"
Map<String, String> savedDays(SharedPreferences prefs) {
  final days = <String, String>{};
  for (final key in prefs.getKeys()) {
    if (!_dayPattern.hasMatch(key)) continue;
    final value = prefs.get(key);
    if (value is String && _ticksPattern.hasMatch(value)) days[key] = value;
  }
  return days;
}

String buildBackup(SharedPreferences prefs) {
  final days = savedDays(prefs);
  final keys = days.keys.toList()..sort();
  return const JsonEncoder.withIndent('  ').convert({
    'app': 'prayer_tracker',
    'version': 1,
    'days': {for (final k in keys) k: days[k]},
  });
}

// Reads a backup file. Throws FormatException if it isn't one of ours.
Map<String, String> parseBackup(String text) {
  final data = jsonDecode(text);
  if (data is! Map || data['app'] != 'prayer_tracker' || data['days'] is! Map) {
    throw const FormatException('Not a Prayer Tracker backup');
  }
  final days = <String, String>{};
  (data['days'] as Map).forEach((key, value) {
    final day = key is String && _dayPattern.hasMatch(key)
        ? parseKey(key)
        : null;
    if (day == null || keyOf(day) != key) return;
    if (value is! String || !_ticksPattern.hasMatch(value)) return;
    days[key] = value;
  });
  return days;
}

// Adds the ticks from a backup. Never removes a tick that is already here.
Future<void> mergeDays(
  SharedPreferences prefs,
  Map<String, String> days,
) async {
  final current = savedDays(prefs);
  for (final e in days.entries) {
    final now = current[e.key] ?? '00000';
    final merged = [
      for (int i = 0; i < 5; i++)
        now[i] == '1' || e.value[i] == '1' ? '1' : '0',
    ].join();
    if (merged != current[e.key]) await prefs.setString(e.key, merged);
  }
}

// Returns false if you closed the file screen without saving
Future<bool> saveBackupFile(SharedPreferences prefs) async {
  final saved = await _channel.invokeMethod<bool>('save', {
    'name': 'prayer-backup-${keyOf(DateTime.now())}.json',
    'text': buildBackup(prefs),
  });
  return saved ?? false;
}

// Returns null if you closed the file screen without choosing a file
Future<Map<String, String>?> pickBackupFile() async {
  final text = await _channel.invokeMethod<String>('open');
  return text == null ? null : parseBackup(text);
}
