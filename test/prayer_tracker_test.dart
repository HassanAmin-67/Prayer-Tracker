import 'dart:async';

import 'package:adhan_dart/adhan_dart.dart' show Coordinates;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prayer_tracker/backup.dart';
import 'package:prayer_tracker/calendar.dart';
import 'package:prayer_tracker/main.dart';
import 'package:prayer_tracker/prayer_logic.dart';
import 'package:prayer_tracker/qibla.dart';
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
    Future<void> open(
      WidgetTester t,
      Size size,
      double textScale, {
      String? name = 'Sam',
    }) async {
      final now = clock();
      SharedPreferences.setMockInitialValues({
        'user_name': ?name,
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

    testWidgets('asks a new user for a name and greets them', (t) async {
      await open(t, const Size(411, 914), 1, name: null);
      expect(find.text('Open month calendar'), findsNothing);
      await t.tap(find.text('Get started'));
      await settle(t);
      expect(find.text('Enter your name'), findsOneWidget);
      await t.enterText(find.byType(TextFormField), '  Aisha ');
      await t.tap(find.text('Get started'));
      await settle(t);
      expect(find.text('Assalam O Alaikum, Aisha'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('welcome screen fits small screens and large text', (t) async {
      await open(t, const Size(360, 640), 2, name: null);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('the name can be changed in settings', (t) async {
      await open(t, const Size(411, 914), 1);
      expect(find.text('Assalam O Alaikum, Sam'), findsOneWidget);
      await t.tap(find.byTooltip('Settings'));
      await settle(t);
      await t.tap(find.text('Sam'));
      await settle(t);
      await t.enterText(find.byType(TextFormField), 'Bilal');
      await t.tap(find.text('Save'));
      await settle(t);
      expect(find.text('Bilal'), findsOneWidget);
      await t.pageBack();
      await settle(t);
      expect(find.text('Assalam O Alaikum, Bilal'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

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
      await t.ensureVisible(find.text('Missed prayers on the widget'));
      await t.pump();
      await t.tap(find.text('Missed prayers on the widget'));
      await settle(t);
      await t.tap(find.text('The last 14 days'));
      await settle(t);
      expect(catchUpDays(await SharedPreferences.getInstance()), 14);
      expect(find.text('The last 14 days'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('a reminder is chosen for one prayer or for all', (t) async {
      await open(t, const Size(411, 914), 1);
      final p = await SharedPreferences.getInstance();
      await t.tap(find.byTooltip('Settings'));
      await settle(t);
      await t.tap(find.text('Asr'));
      await settle(t);
      await t.tap(find.text('Full azaan'));
      await settle(t);
      expect([for (int i = 0; i < 6; i++) reminderMode(p, i)], [1, 1, 2, 1, 1, 1]);
      await t.tap(find.text('Asr'));
      await settle(t);
      await t.tap(find.text('Use "Full azaan" for all'));
      await settle(t);
      expect([for (int i = 0; i < 6; i++) reminderMode(p, i)], List.filled(6, 2));
      await t.pumpWidget(const SizedBox());
    });
  });

  group('qibla', () {
    test('direction and distance match known cities', () {
      expect(qiblaFrom(lahore), closeTo(260.3, .1));
      expect(kmToMakkah(lahore), closeTo(3598, 5));
      expect(qiblaFrom(const Coordinates(51.5074, -0.1278)), closeTo(119, .1));
      expect(qiblaFrom(const Coordinates(40.7128, -74.006)), closeTo(58.5, .1));
      expect(qiblaFrom(const Coordinates(-6.2088, 106.8456)), closeTo(295.2, .1));
    });
    test('turns the short way round', () {
      expect(turnTo(260, 215), 45);
      expect(turnTo(10, 350), 20);
      expect(turnTo(350, 10), -20);
      expect(turnTo(260, -100), 0);
    });

    group('page', () {
      late StreamController<CompassReading> readings;
      final oldCompass = compass, oldAllowed = locationAllowed;
      final oldFind = findPlace;
      setUp(() {
        readings = StreamController.broadcast();
        compass = (_) => readings.stream;
        locationAllowed = () async => false;
      });
      tearDown(() {
        compass = oldCompass;
        locationAllowed = oldAllowed;
        findPlace = oldFind;
        readings.close();
      });
      Future<SharedPreferences> show(WidgetTester t, {double scale = 1}) async {
        final p = await prefsWith({});
        t.view.physicalSize = const Size(360, 640);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearAllTestValues);
        await t.pumpWidget(MaterialApp(home: QiblaPage(prefs: p)));
        await t.pump();
        return p;
      }

      testWidgets('says which way to turn and when to stop', (t) async {
        await show(t, scale: 2);
        expect(find.text('From Lahore'), findsOneWidget);
        readings.add(const CompassReading(215.3));
        await t.pump();
        await t.pump();
        expect(find.text('Turn right 45°'), findsOneWidget);
        for (int i = 0; i < 40; i++) {
          readings.add(const CompassReading(260));
          await t.pump();
        }
        await t.pump();
        expect(find.text('You are facing the Qibla'), findsOneWidget);
        readings.add(const CompassReading(260, weak: true));
        await t.pump();
        await t.pump();
        expect(find.text('You are facing the Qibla'), findsNothing);
        expect(find.textContaining('not sure right now'), findsOneWidget);
        readings.add(const CompassReading(260, tilt: 70));
        await t.pump();
        await t.pump();
        expect(find.text('Hold the phone flat'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
      testWidgets('uses the location and remembers it', (t) async {
        findPlace = () async => const Coordinates(51.5074, -0.1278);
        final p = await show(t);
        await t.ensureVisible(find.text('Use my location'));
        await t.tap(find.text('Use my location'));
        await t.pump();
        await t.pump();
        expect(find.text('From your location'), findsOneWidget);
        expect(find.textContaining('119° from true north'), findsOneWidget);
        expect(p.getDouble('qibla_lat'), 51.5074);
      });
      testWidgets('stays on Lahore when location is refused', (t) async {
        findPlace = () async => throw PlatformException(code: 'denied');
        await show(t);
        await t.ensureVisible(find.text('Use my location'));
        await t.tap(find.text('Use my location'));
        await t.pump();
        await t.pump();
        expect(find.text('From Lahore'), findsOneWidget);
        expect(find.textContaining('Location is not allowed'), findsOneWidget);
      });
      testWidgets('works without a compass', (t) async {
        compass = (_) => Stream.error(PlatformException(code: 'no_compass'));
        await show(t);
        await t.pump();
        expect(find.text('This phone has no compass'), findsOneWidget);
        expect(find.textContaining('260° from true north'), findsOneWidget);
      });
    });
  });
}
