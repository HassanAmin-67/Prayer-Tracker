import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prayer_tracker/backup.dart';
import 'package:prayer_tracker/calendar.dart';
import 'package:prayer_tracker/main.dart';
import 'package:prayer_tracker/prayer_logic.dart';
import 'package:prayer_tracker/reminders.dart';
import 'package:shared_preferences/shared_preferences.dart';

DateTime daysAgo(int n) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - n);
}

Future<SharedPreferences> prefsWith(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  for (final name in ['home_widget', 'home_widget/updates']) {
    messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
  }

  group('widget catch-up', () {
    // late evening, today fully prayed, one prayer missed 5 days ago
    Future<SharedPreferences> sample(int? days) => prefsWith({
      for (int i = 0; i < 40; i++) keyOf(daysAgo(i)): '11111',
      keyOf(daysAgo(5)): '11011',
      'catch_up_days': ?days,
    });

    test('looks 7 days back unless changed', () async {
      expect(widgetDay(await sample(null)), daysAgo(5));
    });
    test('a shorter choice ignores older days', () async {
      expect(widgetDay(await sample(3)), daysAgo(0));
      expect(widgetDay(await sample(0)), daysAgo(0));
    });
    test('a longer choice finds older days', () async {
      final p = await sample(7);
      await p.setString(keyOf(daysAgo(5)), '11111');
      await p.setString(keyOf(daysAgo(20)), '01111');
      expect(widgetDay(p), daysAgo(0));
      await saveCatchUpDays(p, 30);
      expect(widgetDay(p), daysAgo(20));
    });
    test('days before the first tick are not missed', () async {
      final p = await prefsWith({
        keyOf(daysAgo(0)): '11111',
        keyOf(daysAgo(1)): '11111',
        'catch_up_days': 30,
      });
      expect(widgetDay(p), daysAgo(0));
    });
  });

  group('backup', () {
    test('saves and restores without removing ticks', () async {
      final old = await prefsWith({
        '2026-10-02': '11100',
        '2026-10-03': '11111',
        'reminder_mode_0': 2,
      });
      final text = buildBackup(old);
      final p = await prefsWith({'2026-10-02': '00011', '2026-10-05': '10000'});
      await mergeDays(p, parseBackup(text));
      expect(savedDays(p), {
        '2026-10-02': '11111',
        '2026-10-03': '11111',
        '2026-10-05': '10000',
      });
    });
    test('refuses other files and skips damaged days', () {
      expect(() => parseBackup('hello'), throwsFormatException);
      expect(() => parseBackup('{"days":{}}'), throwsFormatException);
      expect(
        parseBackup(
          '{"app":"prayer_tracker","days":'
          '{"2026-02-31":"11111","2026-10-02":"9","2026-10-03":"11111"}}',
        ),
        {'2026-10-03': '11111'},
      );
    });
  });

  test('reminder numbers stay the same from day to day', () async {
    final p = await prefsWith({'reminder_mode_5': modeOff});
    final a = plannedReminders(p, DateTime(2026, 12, 20, 1));
    final b = plannedReminders(p, DateTime(2026, 12, 21, 1));
    expect(a.map((r) => r.id).toSet().length, a.length);
    final byId = {for (final r in a) r.id: r.time};
    for (final r in b.where((r) => byId.containsKey(r.id))) {
      expect(r.time, byId[r.id]);
    }
    expect(b.length - b.where((r) => byId.containsKey(r.id)).length, 5);
    expect(a.any((r) => r.name == 'Jumma'), isFalse);
  });

  group('prayer states', () {
    test('only the prayer whose time it is now is current', () async {
      addTearDown(() => clock = DateTime.now);
      final day = DateTime(2026, 12, 26);
      final p = await prefsWith({keyOf(day): '10000'});
      clock = () => DateTime(2026, 12, 26, 15, 50);
      expect(statesFor(p, day), [
        PrayerState.done,
        PrayerState.missed,
        PrayerState.current,
        PrayerState.locked,
        PrayerState.locked,
      ]);
      clock = () => DateTime(2026, 12, 27, 0, 1);
      expect(statesFor(p, day)[4], PrayerState.missed);
    });
  });

  group('screen', () {
    Future<void> open(WidgetTester t, Size size, double textScale) async {
      final now = clock();
      SharedPreferences.setMockInitialValues({
        for (int i = 0; i < 20; i++)
          keyOf(DateTime(now.year, now.month, now.day - i)): '10000',
      });
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      await t.pumpWidget(const PrayerApp());
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
    }

    Future<void> settle(WidgetTester t) async {
      await t.pump();
      await t.pump(const Duration(seconds: 1));
    }

    setUp(() => clock = () => DateTime(2026, 12, 26, 15, 50));
    tearDown(() => clock = DateTime.now);

    for (final size in const [Size(411, 914), Size(360, 640), Size(914, 411)]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('fits $size with text at $scale', (t) async {
          await open(t, size, scale);
          expect(t.takeException(), isNull);
          await t.scrollUntilVisible(
            find.text('Open month calendar'),
            100,
            scrollable: find.byType(Scrollable).first,
          );
          await t.ensureVisible(find.text('Open month calendar'));
          await t.pump();
          await t.tap(find.text('Open month calendar'));
          await settle(t);
          expect(t.takeException(), isNull);
          expect(find.text('December 2026'), findsOneWidget);
          await t.tap(find.text('December 2026'));
          await settle(t);
          expect(t.takeException(), isNull);
          await t.tapAt(const Offset(5, 5));
          await settle(t);
          await t.drag(find.byType(ListView), const Offset(0, 3000));
          await settle(t);
          await t.tap(find.byTooltip('Settings'));
          await settle(t);
          expect(t.takeException(), isNull);
          expect(find.text('Save backup'), findsOneWidget);
          await t.pumpWidget(const SizedBox());
        });
      }
    }

    testWidgets('ticks the current prayer but not a locked one', (t) async {
      await open(t, const Size(411, 914), 1);
      final p = await SharedPreferences.getInstance();
      await t.tap(find.text('Mark prayed'));
      await t.tap(find.text('Maghrib'));
      await t.pump();
      expect(p.getString('2026-12-26'), '10100');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('moves to the new day after midnight', (t) async {
      clock = () => DateTime(2026, 12, 31, 23, 59);
      await open(t, const Size(411, 914), 1);
      expect(find.text('Thursday, 31 Dec'), findsOneWidget);
      clock = () => DateTime(2027, 1, 1, 0, 0, 30);
      await t.pump(const Duration(minutes: 1));
      await settle(t);
      expect(find.text('Friday, 1 Jan'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('stays on another day you chose', (t) async {
      await open(t, const Size(411, 914), 1);
      await t.tap(find.text('22'));
      clock = () => DateTime(2026, 12, 27, 0, 0, 30);
      await t.pump(const Duration(minutes: 1));
      expect(find.text('Tuesday, 22 Dec'), findsOneWidget);
      await t.tap(find.text('Back to today'));
      await settle(t);
      expect(find.text('Sunday, 27 Dec'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('month calendar opens another month and day', (t) async {
      await open(t, const Size(411, 914), 1);
      await t.tap(find.text('Open month calendar'));
      await settle(t);
      await t.tap(find.text('December 2026'));
      await settle(t);
      await t.tap(find.text('Oct'));
      await settle(t);
      await t.tap(
        find.descendant(
          of: find.byType(MonthCalendar),
          matching: find.text('7'),
        ),
      );
      await settle(t);
      expect(find.text('Wednesday, 7 Oct'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('catch-up choice is saved', (t) async {
      await open(t, const Size(411, 914), 1);
      await t.tap(find.byTooltip('Settings'));
      await settle(t);
      await t.ensureVisible(find.text('14 days'));
      await t.pump();
      await t.tap(find.text('14 days'));
      await t.pump();
      expect(catchUpDays(await SharedPreferences.getInstance()), 14);
      await t.pumpWidget(const SizedBox());
    });
  });
}
