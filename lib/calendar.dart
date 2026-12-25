import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'prayer_logic.dart';
import 'theme.dart';

// Dates share a row of seven, so their text can only grow so far
TextScaler dateScaler(BuildContext context) =>
    MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);

// The five small dots under a date
class DayDots extends StatelessWidget {
  const DayDots(this.states, {super.key});
  final List<PrayerState>? states; // null: a day before you used the app

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < 5; i++)
          Container(
            width: 5,
            height: 5,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: switch (states?[i]) {
                null => Colors.transparent,
                PrayerState.done => c.accent,
                PrayerState.missed => c.missed,
                _ => c.faint,
              },
            ),
          ),
      ],
    );
  }
}

List<PrayerState>? dotStates(SharedPreferences prefs, DateTime date) {
  final first = firstTrackedDay(prefs);
  final now = clock();
  final today = DateTime(now.year, now.month, now.day);
  if (date.isBefore(first ?? today)) return null;
  return statesFor(prefs, date);
}

String spokenDay(SharedPreferences prefs, DateTime date) {
  final now = clock();
  final today = DateTime(now.year, now.month, now.day);
  final done = doneFor(prefs, date).where((b) => b).length;
  return '${weekdayNames[date.weekday - 1]} ${date.day} ${months[date.month - 1]}'
      '${date == today ? ', today' : ''}'
      '${date.isAfter(today) || dotStates(prefs, date) == null ? '' : ', $done of 5 prayed'}';
}

// Weeks run Monday to Sunday. Page 0 starts on 30 December 2019.
final _firstMonday = DateTime.utc(2019, 12, 30);
const weekPages = 2140; // up to the end of 2060

int weekPageFor(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).difference(_firstMonday).inDays ~/ 7;

DateTime weekDay(int page, int i) => DateTime(
  _firstMonday.year,
  _firstMonday.month,
  _firstMonday.day + page * 7 + i,
);

class WeekStrip extends StatelessWidget {
  const WeekStrip({
    super.key,
    required this.prefs,
    required this.controller,
    required this.selected,
    required this.onSelect,
  });

  final SharedPreferences prefs;
  final PageController controller;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final scaler = dateScaler(context);
    return SizedBox(
      height: 34 + scaler.scale(17) * 1.45 + scaler.scale(12) * 1.45,
      child: PageView.builder(
        controller: controller,
        itemCount: weekPages,
        itemBuilder: (context, page) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              for (int i = 0; i < 7; i++)
                Expanded(child: _day(c, scaler, weekDay(page, i))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _day(AppColors c, TextScaler scaler, DateTime date) {
    final isSelected = date == selected;
    final now = clock();
    final isToday = date == DateTime(now.year, now.month, now.day);
    return Semantics(
      button: true,
      selected: isSelected,
      label: spokenDay(prefs, date),
      excludeSemantics: true,
      onTap: () => onSelect(date),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelect(date),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: isSelected ? c.soft : null,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                weekdays[date.weekday - 1],
                textScaler: scaler,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  color: isSelected ? c.text : c.subtle,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${date.day}',
                textScaler: scaler,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: isToday ? c.accent : c.text,
                ),
              ),
              const SizedBox(height: 4),
              DayDots(dotStates(prefs, date)),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------- month calendar ----------
const _firstYear = 2020;
const _lastYear = 2060;

// Opens the month calendar. Returns the day you tapped, if any.
Future<DateTime?> openMonthCalendar(
  BuildContext context,
  SharedPreferences prefs,
  DateTime selected,
) {
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => MonthCalendar(prefs: prefs, selected: selected),
  );
}

class MonthCalendar extends StatefulWidget {
  const MonthCalendar({super.key, required this.prefs, required this.selected});
  final SharedPreferences prefs;
  final DateTime selected;

  @override
  State<MonthCalendar> createState() => _MonthCalendarState();
}

class _MonthCalendarState extends State<MonthCalendar> {
  static const _pages = 12 * (_lastYear - _firstYear + 1);
  int _pageFor(DateTime d) =>
      ((d.year - _firstYear) * 12 + d.month - 1).clamp(0, _pages - 1);
  DateTime _monthFor(int page) =>
      DateTime(_firstYear + page ~/ 12, page % 12 + 1);

  late int page = _pageFor(widget.selected);
  late PageController controller = PageController(initialPage: page);
  bool choosingMonth = false;
  late int year = _monthFor(page).year;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _step(int by) {
    if (choosingMonth) {
      setState(() => year = (year + by).clamp(_firstYear, _lastYear));
      return;
    }
    controller.animateToPage(
      page + by,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  void _chooseMonth(int month) {
    final old = controller;
    setState(() {
      page = _pageFor(DateTime(year, month));
      controller = PageController(initialPage: page);
      choosingMonth = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final scaler = dateScaler(context);
    final month = _monthFor(page);
    final canGoBack = choosingMonth ? year > _firstYear : page > 0;
    final canGoOn = choosingMonth ? year < _lastYear : page < _pages - 1;
    final rowHeight = 22 + scaler.scale(15) * 2;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: choosingMonth ? 'Previous year' : 'Previous month',
                onPressed: canGoBack ? () => _step(-1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Center(
                  child: TextButton(
                    onPressed: () => setState(() {
                      choosingMonth = !choosingMonth;
                      year = month.year;
                    }),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        children: [
                          Text(
                            choosingMonth
                                ? '$year'
                                : '${months[month.month - 1]} ${month.year}',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: c.text,
                            ),
                          ),
                          Icon(
                            choosingMonth
                                ? Icons.arrow_drop_up
                                : Icons.arrow_drop_down,
                            color: c.subtle,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: choosingMonth ? 'Next year' : 'Next month',
                onPressed: canGoOn ? () => _step(1) : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (choosingMonth)
            _monthButtons(c, month)
          else ...[
            Row(
              children: [
                for (final d in weekdays)
                  Expanded(
                    child: Text(
                      d,
                      textAlign: TextAlign.center,
                      textScaler: scaler,
                      maxLines: 1,
                      style: TextStyle(fontSize: 12, color: c.subtle),
                    ),
                  ),
              ],
            ),
            SizedBox(
              height: rowHeight * 6,
              child: PageView.builder(
                controller: controller,
                itemCount: _pages,
                onPageChanged: (p) => setState(() => page = p),
                itemBuilder: (_, p) =>
                    _grid(c, scaler, _monthFor(p), rowHeight),
              ),
            ),
            _legend(c),
          ],
          const SizedBox(height: 8),
          TextButton(
            onPressed: () {
              final now = clock();
              Navigator.pop(context, DateTime(now.year, now.month, now.day));
            },
            child: const Text('Go to today'),
          ),
        ],
      ),
    );
  }

  Widget _legend(AppColors c) {
    Widget item(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(fontSize: 13, color: c.subtle)),
      ],
    );
    return Wrap(
      spacing: 18,
      alignment: WrapAlignment.center,
      children: [
        item(c.accent, 'Prayed'),
        item(c.missed, 'Missed'),
        item(c.faint, 'Not yet'),
      ],
    );
  }

  Widget _monthButtons(AppColors c, DateTime current) {
    return Column(
      children: [
        for (int row = 0; row < 4; row++)
          Row(
            children: [
              for (int m = row * 3 + 1; m <= row * 3 + 3; m++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Builder(
                      builder: (_) {
                        final isCurrent =
                            year == current.year && m == current.month;
                        return FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(56),
                            backgroundColor: isCurrent ? c.accent : c.card,
                            foregroundColor: isCurrent ? c.onAccent : c.text,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          onPressed: () => _chooseMonth(m),
                          child: Text(months[m - 1].substring(0, 3)),
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _grid(
    AppColors c,
    TextScaler scaler,
    DateTime month,
    double rowHeight,
  ) {
    final blanks = month.weekday - 1; // Monday first
    final total = DateTime(month.year, month.month + 1, 0).day;
    return Column(
      children: [
        for (int start = 1 - blanks; start <= total; start += 7)
          SizedBox(
            height: rowHeight,
            child: Row(
              children: [
                for (int n = start; n < start + 7; n++)
                  Expanded(
                    child: n < 1 || n > total
                        ? const SizedBox()
                        : _cell(
                            c,
                            scaler,
                            DateTime(month.year, month.month, n),
                          ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _cell(AppColors c, TextScaler scaler, DateTime date) {
    final now = clock();
    final isToday = date == DateTime(now.year, now.month, now.day);
    final isSelected = date == widget.selected;
    final size = scaler.scale(15) * 2;
    void choose() => Navigator.pop(context, date);

    return Semantics(
      button: true,
      selected: isSelected,
      label: spokenDay(widget.prefs, date),
      excludeSemantics: true,
      onTap: choose,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: choose,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? c.accent : null,
                border: isToday && !isSelected
                    ? Border.all(color: c.accent, width: 1.6)
                    : null,
              ),
              child: Text(
                '${date.day}',
                textScaler: scaler,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: isSelected || isToday
                      ? FontWeight.w700
                      : FontWeight.w400,
                  color: isSelected ? c.onAccent : c.text,
                ),
              ),
            ),
            const SizedBox(height: 3),
            DayDots(dotStates(widget.prefs, date)),
          ],
        ),
      ),
    );
  }
}
