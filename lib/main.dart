import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'calendar.dart';
import 'name.dart';
import 'prayer_logic.dart';
import 'qibla.dart';
import 'reminders.dart';
import 'settings.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  HomeWidget.registerInteractivityCallback(widgetBackgroundCallback);
  runApp(const PrayerApp());
}

class PrayerApp extends StatelessWidget {
  const PrayerApp({super.key});

  @override
  Widget build(BuildContext context) {
    // light or dark follows the phone's own setting
    return MaterialApp(
      title: 'Prayer Tracker',
      debugShowCheckedModeBanner: false,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  SharedPreferences? prefs;
  late DateTime today;
  late DateTime selected;
  late PageController weekController;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(moveToNewDay);
    });
    final now = clock();
    today = DateTime(now.year, now.month, now.day);
    selected = today;
    weekController = PageController(initialPage: weekPageFor(today));
    HomeWidget.initiallyLaunchedFromHomeWidget().then(handleWidgetLaunch);
    HomeWidget.widgetClicked.listen(handleWidgetLaunch);
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => prefs = p);
      updateHomeWidget(p);
      // A new user gives a name first, then sees the notification question
      if (userName(p).isNotEmpty) startReminders(p);
    });
  }

  void startReminders(SharedPreferences p) =>
      initReminders().then((_) => scheduleReminders(p));

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    weekController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    setState(moveToNewDay);
    final p = prefs;
    if (p == null) return;
    p.reload().then((_) {
      if (mounted) setState(() {});
      updateHomeWidget(p);
      if (userName(p).isNotEmpty) topUpReminders(p);
    });
  }

  // The app can stay open past midnight. If it was showing "today", it moves
  // on to the new day, so a tick can't land on yesterday by mistake.
  void moveToNewDay() {
    final now = clock();
    final newToday = DateTime(now.year, now.month, now.day);
    if (newToday == today) return;
    final wasOnToday = selected == today;
    today = newToday;
    if (wasOnToday) {
      selected = newToday;
      showWeekOf(newToday);
    }
  }

  void showWeekOf(DateTime day) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !weekController.hasClients) return;
      weekController.jumpToPage(weekPageFor(day).clamp(0, weekPages - 1));
    });
  }

  void goTo(DateTime day) {
    setState(() => selected = day);
    showWeekOf(day);
  }

  // Opens the day the widget was showing when you tapped it
  void handleWidgetLaunch(Uri? uri) {
    if (uri == null || uri.host != 'open') return;
    final day = parseKey(uri.queryParameters['d'] ?? '');
    if (day == null || !mounted) return;
    goTo(day);
  }

  Future<void> toggle(int i) async {
    final p = prefs;
    if (p == null || !isUnlocked(selected, i)) return;
    final done = doneFor(p, selected);
    done[i] = !done[i];
    await p.setString(keyOf(selected), done.map((b) => b ? '1' : '0').join());
    if (mounted) setState(() {});
    updateHomeWidget(p);
  }

  Future<void> openMonth() async {
    final p = prefs;
    if (p == null) return;
    final day = await openMonthCalendar(context, p, selected);
    if (day != null && mounted) goTo(day);
  }

  // ---------- screen ----------
  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final p = prefs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: c.background,
            systemNavigationBarIconBrightness: isDark
                ? Brightness.light
                : Brightness.dark,
          ),
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: p == null
                  ? const SizedBox.expand()
                  : userName(p).isEmpty
                  ? WelcomePage(
                      prefs: p,
                      onDone: () {
                        setState(() {});
                        startReminders(p);
                      },
                    )
                  : LayoutBuilder(
                      builder: (context, box) {
                        // Rows grow to fill a tall screen. If the text is too
                        // big to fit, the page scrolls instead.
                        final row = ((box.maxHeight - 390) / 5).clamp(
                          68.0,
                          92.0,
                        );
                        return ListView(
                          padding: const EdgeInsets.only(bottom: 16),
                          children: [
                            buildHeader(c, p),
                            WeekStrip(
                              prefs: p,
                              controller: weekController,
                              selected: selected,
                              onSelect: (d) => setState(() => selected = d),
                            ),
                            const SizedBox(height: 6),
                            buildSummary(c, p),
                            const SizedBox(height: 4),
                            for (int i = 0; i < 5; i++)
                              buildPrayer(c, p, i, row),
                            const SizedBox(height: 6),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(52),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                ),
                                onPressed: openMonth,
                                child: const Text(
                                  'Open month calendar',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildHeader(AppColors c, SharedPreferences p) {
    final year = selected.year == today.year ? '' : ' ${selected.year}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 8, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$greetingLine ${userName(p)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: c.subtle),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${weekdayNames[selected.weekday - 1]}, ${selected.day} '
                    '${months[selected.month - 1].substring(0, 3)}$year',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: c.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Qibla',
            onPressed: () => openQibla(context, p),
            icon: Icon(Icons.explore_outlined, color: c.text),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => openSettings(context, p, () {
              if (mounted) setState(() {});
              updateHomeWidget(p);
            }),
            icon: Icon(Icons.tune, color: c.text),
          ),
        ],
      ),
    );
  }

  Widget buildSummary(AppColors c, SharedPreferences p) {
    final count = doneFor(p, selected).where((b) => b).length;
    final style = TextStyle(fontSize: 14, color: c.subtle);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        alignment: Alignment.center,
        width: double.infinity,
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Text('$count of 5 prayed', style: style),
              if (selected == today)
                Text(untilNextPrayer(), style: style)
              else
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 40),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                  onPressed: () => goTo(today),
                  child: const Text('Back to today'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String untilNextPrayer() {
    final now = clock();
    for (int d = 0; d < 2; d++) {
      final day = DateTime(now.year, now.month, now.day + d);
      final times = timesFor(day);
      for (int i = 0; i < 5; i++) {
        if (!times[i].isAfter(now)) continue;
        final left = times[i].difference(now);
        final h = left.inHours;
        final m = left.inMinutes % 60;
        final text = h > 0 ? '${h}h ${m}m' : '${m < 1 ? 1 : m} min';
        return '${prayerName(day, i)} in $text';
      }
    }
    return '';
  }

  Widget buildPrayer(
    AppColors c,
    SharedPreferences p,
    int i,
    double minHeight,
  ) {
    final state = statesFor(p, selected)[i];
    final isNow = state == PrayerState.current;
    final isLocked = state == PrayerState.locked;
    final name = prayerName(selected, i);
    final time = formatTime(timesFor(selected)[i]);
    final until = i == 0 ? ', until ${formatTime(sunriseFor(selected))}' : '';
    final missed = state == PrayerState.missed ? '  ·  Missed' : '';

    final Widget mark = switch (state) {
      PrayerState.done => Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(shape: BoxShape.circle, color: c.accent),
        child: Icon(Icons.check_rounded, size: 20, color: c.onAccent),
      ),
      PrayerState.missed => Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: c.missed, width: 2),
        ),
      ),
      PrayerState.locked => Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Icon(Icons.lock_outline, size: 20, color: c.subtle),
      ),
      PrayerState.current => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: c.onAccent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          'Mark prayed',
          textScaler: MediaQuery.textScalerOf(context)
              .clamp(maxScaleFactor: 1.3),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: c.accent,
          ),
        ),
      ),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Semantics(
        checked: state == PrayerState.done,
        enabled: !isLocked,
        child: Material(
          color: isNow ? c.accent : c.card,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: isLocked ? null : () => toggle(i),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: isNow ? minHeight + 12 : minHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: TextStyle(
                              fontSize: isNow ? 20 : 17,
                              fontWeight: FontWeight.w700,
                              color: isNow
                                  ? c.onAccent
                                  : (isLocked ? c.subtle : c.text),
                            ),
                          ),
                          Text.rich(
                            TextSpan(
                              text: '$time$until',
                              children: [
                                TextSpan(
                                  text: missed,
                                  style: TextStyle(color: c.missed),
                                ),
                              ],
                            ),
                            style: TextStyle(
                              fontSize: 14,
                              color: isNow ? c.onAccent : c.subtle,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    mark,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
