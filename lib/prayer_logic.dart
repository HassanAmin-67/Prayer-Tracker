import 'dart:ui';

import 'package:adhan_dart/adhan_dart.dart';
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reminders.dart';

const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const weekdayNames = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
];
const months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July',
  'August', 'September', 'October', 'November', 'December',
];
const prayers = ['Fajr', 'Dhuhr', 'Asr', 'Maghrib', 'Isha'];

// Where the app gets the time from (tests replace it)
DateTime Function() clock = DateTime.now;

String prayerName(DateTime day, int i) =>
    i == 1 && day.weekday == DateTime.friday ? 'Jumma' : prayers[i];

String formatTime(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m ${t.hour < 12 ? 'AM' : 'PM'}';
}

// Location used for prayer times (Lahore)
const _coordinates = Coordinates(31.5497, 74.3436);

String keyOf(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? parseKey(String s) {
  final p = s.split('-');
  if (p.length != 3) return null;
  final y = int.tryParse(p[0]);
  final m = int.tryParse(p[1]);
  final d = int.tryParse(p[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

List<bool> doneFor(SharedPreferences prefs, DateTime d) {
  final saved = prefs.getString(keyOf(d));
  if (saved == null || saved.length != 5) return List.filled(5, false);
  return saved.split('').map((c) => c == '1').toList();
}

PrayerTimes _prayerTimes(DateTime d) {
  final params = CalculationMethodParameters.karachi();
  params.madhab = Madhab.hanafi;
  return PrayerTimes(
    coordinates: _coordinates,
    date: DateTime(d.year, d.month, d.day, 12),
    calculationParameters: params,
    precision: true,
  );
}

// Sunrise on a given day (Fajr ends at sunrise)
DateTime sunriseFor(DateTime d) => _prayerTimes(d).sunrise.toLocal();

// Start time of each of the 5 prayers on a given day
List<DateTime> timesFor(DateTime d) {
  final t = _prayerTimes(d);
  return [t.fajr, t.dhuhr, t.asr, t.maghrib, t.isha]
      .map((x) => x.toLocal())
      .toList();
}

bool isUnlocked(DateTime d, int i) => !clock().isBefore(timesFor(d)[i]);

// current: its time has started and the next prayer's has not
enum PrayerState { done, current, missed, locked }

List<PrayerState> statesFor(SharedPreferences prefs, DateTime day) {
  final now = clock();
  final done = doneFor(prefs, day);
  final times = timesFor(day);
  // each prayer's turn ends when the next one starts; Isha's ends at midnight
  final ends = [
    sunriseFor(day),
    ...times.sublist(2),
    DateTime(day.year, day.month, day.day + 1),
  ];
  return [
    for (int i = 0; i < 5; i++)
      if (done[i])
        PrayerState.done
      else if (now.isBefore(times[i]))
        PrayerState.locked
      else if (now.isBefore(ends[i]))
        PrayerState.current
      else
        PrayerState.missed,
  ];
}

int missedCount(SharedPreferences prefs, DateTime d) {
  final done = doneFor(prefs, d);
  int c = 0;
  for (int i = 0; i < 5; i++) {
    if (isUnlocked(d, i) && !done[i]) c++;
  }
  return c;
}

// The first day with a saved tick, or null if nothing was ever ticked.
// Days before it are not "missed", the app just wasn't in use yet.
DateTime? firstTrackedDay(SharedPreferences prefs) {
  String? first;
  for (final key in prefs.getKeys()) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(key)) continue;
    if (first != null && key.compareTo(first) >= 0) continue;
    if (doneFor(prefs, parseKey(key)!).contains(true)) first = key;
  }
  return first == null ? null : parseKey(first);
}

// How many days back the widget looks for missed prayers (0 = today only)
const catchUpChoices = [0, 3, 7, 14, 30];

int catchUpDays(SharedPreferences prefs) {
  final saved = prefs.getInt('catch_up_days');
  return catchUpChoices.contains(saved) ? saved! : 7;
}

Future<void> saveCatchUpDays(SharedPreferences prefs, int days) async {
  await prefs.setInt('catch_up_days', days);
}

// Which day the widget shows
DateTime widgetDay(SharedPreferences prefs, [DateTime? at]) {
  final now = at ?? clock();
  final todayDate = DateTime(now.year, now.month, now.day);
  if (missedCount(prefs, todayDate) > 0) return todayDate;
  final first = firstTrackedDay(prefs);
  if (first == null) return todayDate;
  for (int back = 1; back <= catchUpDays(prefs); back++) {
    final d = DateTime(todayDate.year, todayDate.month, todayDate.day - back);
    if (d.isBefore(first)) break;
    if (missedCount(prefs, d) > 0) return d;
  }
  return todayDate;
}

// Widget taps only tick, they never untick
Future<void> markDone(SharedPreferences prefs, DateTime day, int i) async {
  if (!isUnlocked(day, i)) return;
  final done = doneFor(prefs, day);
  if (done[i]) return;
  done[i] = true;
  await prefs.setString(keyOf(day), done.map((b) => b ? '1' : '0').join());
}

Future<void> updateHomeWidget(SharedPreferences prefs) async {
  try {
    final now = clock();
    final todayDate = DateTime(now.year, now.month, now.day);
    final day = widgetDay(prefs);
    final states = statesFor(prefs, day);
    final names = [for (int i = 0; i < 5; i++) prayerName(day, i)];
    final count = '${doneFor(prefs, day).where((b) => b).length} of 5';
    final isToday = day == todayDate;
    final label = isToday
        ? 'Today'
        : '${weekdays[day.weekday - 1]} ${day.day} ${months[day.month - 1].substring(0, 3)}, catch up';
    final next = states.indexOf(PrayerState.locked);
    final detail = isToday && next >= 0
        ? '${names[next]} at ${formatTime(timesFor(day)[next])}'
        : count;

    // tells the Android side which day the taps belong to
    await HomeWidget.saveWidgetData<String>('widget_day', keyOf(day));
    // moments when the widget must be redrawn: each prayer time and midnight
    final redrawAt = <int>[];
    for (int d = 0; d < 3; d++) {
      final dd = DateTime(now.year, now.month, now.day + d);
      for (final t in timesFor(dd)) {
        redrawAt.add(t.add(const Duration(seconds: 3)).millisecondsSinceEpoch);
      }
      redrawAt.add(
        DateTime(now.year, now.month, now.day + d + 1, 0, 0, 5).millisecondsSinceEpoch,
      );
    }
    redrawAt.removeWhere((t) => t <= now.millisecondsSinceEpoch);
    await HomeWidget.saveWidgetData<String>('refresh_times', redrawAt.join(','));    
    // what the widget shows; PrayerWidgetCard.kt draws it
    await HomeWidget.saveWidgetData<String>('widget_label', label);
    await HomeWidget.saveWidgetData<String>('widget_detail', detail);
    await HomeWidget.saveWidgetData<String>('widget_names', names.join(','));
    await HomeWidget.saveWidgetData<String>(
      'widget_states',
      states.map((s) => s.name).join(','),
    );
    await HomeWidget.updateWidget(
      qualifiedAndroidName: 'com.example.prayer_tracker.PrayerWidgetProvider',
    );
  } catch (e) {
    debugPrint('Widget update failed: $e');
  }
}

// Runs in the background when you tap a circle, or when a redraw alarm fires
@pragma('vm:entry-point')
Future<void> widgetBackgroundCallback(Uri? uri) async {
  if (uri == null) return;

  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  // a prayer time arrived: just redraw the widget
  if (uri.host == 'refresh') {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await updateHomeWidget(prefs);
    // keeps reminders going even if you only ever use the widget
    await topUpReminders(prefs);
    return;
  }

  // a circle was tapped: tick that prayer
  if (uri.host != 'tick') return;
  final i = int.tryParse(uri.queryParameters['i'] ?? '');
  final day = parseKey(uri.queryParameters['d'] ?? '');
  if (i == null || i < 0 || i > 4 || day == null) return;

  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  await markDone(prefs, day, i);
  await updateHomeWidget(prefs);
}