import 'dart:async';
import 'dart:math';

import 'package:adhan_dart/adhan_dart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'prayer_logic.dart';
import 'theme.dart';

// The Android side is in Qibla.kt
const _location = MethodChannel('prayer_tracker/location');
const _compass = EventChannel('prayer_tracker/compass');

// Close enough to say "you are facing the Qibla", in degrees
const _aligned = 3;
// Held up like this, a phone's compass is not reliable
const _maxTilt = 40;

class CompassReading {
  const CompassReading(this.heading, {this.tilt = 0, this.weak = false});
  final double heading; // where the top of the phone points, from true north
  final double tilt; // 0 is lying flat
  final bool weak; // the phone doubts its own compass, or metal is close by
}

// Where the readings and the location come from (tests replace these)
Stream<CompassReading> Function(Coordinates) compass = (place) => _compass
    .receiveBroadcastStream({'lat': place.latitude, 'lon': place.longitude})
    .map(
      (e) => CompassReading(
        (e as Map)['heading'] as double,
        tilt: e['tilt'] as double,
        weak: e['weak'] as bool,
      ),
    );
Future<bool> Function() locationAllowed = () async =>
    await _location.invokeMethod<bool>('allowed') ?? false;
Future<Coordinates> Function() findPlace = () async {
  final p = await _location.invokeMapMethod<String, double>('find');
  return Coordinates(p!['lat']!, p['lon']!);
};

double qiblaFrom(Coordinates place) => Qibla.qibla(place);

// Degrees to turn: positive is right, negative is left
double turnTo(double target, double heading) =>
    (target - heading + 540) % 360 - 180;

int kmToMakkah(Coordinates place) {
  double rad(double d) => d * pi / 180;
  final a = rad(place.latitude), b = rad(Qibla.makkah.latitude);
  final d = rad(Qibla.makkah.longitude - place.longitude);
  final h =
      pow(sin((b - a) / 2), 2) + cos(a) * cos(b) * pow(sin(d / 2), 2);
  return (2 * 6371 * asin(min(1, sqrt(h)))).round();
}

Coordinates? _savedPlace(SharedPreferences p) {
  final lat = p.getDouble('qibla_lat'), lon = p.getDouble('qibla_lon');
  return lat == null || lon == null ? null : Coordinates(lat, lon);
}

Future<void> openQibla(BuildContext context, SharedPreferences prefs) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => QiblaPage(prefs: prefs)),
    );

class QiblaPage extends StatefulWidget {
  const QiblaPage({super.key, required this.prefs});
  final SharedPreferences prefs;

  @override
  State<QiblaPage> createState() => _QiblaPageState();
}

class _QiblaPageState extends State<QiblaPage> {
  late Coordinates? found = _savedPlace(widget.prefs);
  StreamSubscription<CompassReading>? _sub;
  CompassReading? reading;
  double _heading = 0; // smoothed, so the needle does not shake
  bool noCompass = false;
  bool searching = false;
  bool wasAligned = false;
  String? problem;

  Coordinates get place => found ?? lahore;

  @override
  void initState() {
    super.initState();
    _listen();
    // Asked and allowed before: bring the location up to date quietly
    locationAllowed()
        .then((ok) {
          if (ok && mounted) _find(quiet: true);
        })
        .catchError((Object e) => debugPrint('Location check failed: $e'));
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _listen() {
    _sub?.cancel();
    _sub = compass(place).listen(
      (r) {
        final first = reading == null;
        _heading = first
            ? r.heading
            : _heading + turnTo(r.heading, _heading) * .2;
        final now = !_doubtful(r) && _turn.abs() <= _aligned;
        if (now && !wasAligned) HapticFeedback.mediumImpact();
        setState(() {
          reading = r;
          wasAligned = now;
        });
      },
      onError: (Object e) {
        debugPrint('No compass: $e');
        if (mounted) setState(() => noCompass = true);
      },
    );
  }

  bool _doubtful(CompassReading r) => r.weak || r.tilt > _maxTilt;

  double get _turn => turnTo(qiblaFrom(place), _heading);

  Future<void> _find({bool quiet = false}) async {
    if (searching) return;
    setState(() {
      searching = true;
      problem = null;
    });
    try {
      final p = await findPlace();
      await widget.prefs.setDouble('qibla_lat', p.latitude);
      await widget.prefs.setDouble('qibla_lon', p.longitude);
      if (!mounted) return;
      found = p;
      _listen(); // true north differs a little from place to place
    } on PlatformException catch (e) {
      if (!quiet) {
        problem = switch (e.code) {
          'denied' =>
            'Location is not allowed, so this uses ${found == null ? 'Lahore' : 'your last place'}. '
                'You can allow it in your phone\'s settings.',
          'off' => 'Location is switched off on this phone.',
          _ => 'Your location could not be found. Please try again.',
        };
      }
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final r = reading;
    final qibla = qiblaFrom(place);
    final live = r != null && !noCompass;
    final turn = _turn;
    final aligned = live && wasAligned;

    final message = noCompass
        ? 'This phone has no compass'
        : r == null
        ? 'Starting the compass'
        : r.tilt > _maxTilt
        ? 'Hold the phone flat'
        : aligned
        ? 'You are facing the Qibla'
        : 'Turn ${turn > 0 ? 'right' : 'left'} ${turn.abs().round()}°';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Qibla'),
        backgroundColor: c.background,
        foregroundColor: c.text,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                children: [
                  Text(
                    found == null ? 'From Lahore' : 'From your location',
                    style: TextStyle(fontSize: 15, color: c.subtle),
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    label: 'Qibla compass',
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 320),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: CustomPaint(
                          painter: _DialPainter(
                            c,
                            heading: live ? _heading : 0,
                            qibla: qibla,
                            aligned: aligned,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Semantics(
                    liveRegion: aligned,
                    child: Text(
                      message,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: aligned ? c.accent : c.text,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${qibla.round()}° from true north  ·  '
                    '${kmToMakkah(place)} km to Makkah',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: c.subtle),
                  ),
                  if (live && r.weak) ...[
                    const SizedBox(height: 16),
                    _Note(
                      c,
                      Icons.warning_amber_rounded,
                      'The compass is not sure right now. Move away from metal '
                      'or magnets, then draw a figure 8 in the air with the phone.',
                    ),
                  ],
                  if (problem != null) ...[
                    const SizedBox(height: 16),
                    _Note(c, Icons.location_off_outlined, problem!),
                  ],
                  const SizedBox(height: 20),
                  OutlinedButton.icon(
                    onPressed: searching ? null : _find,
                    icon: const Icon(Icons.my_location, size: 20),
                    label: Text(
                      searching
                          ? 'Finding your location'
                          : found == null
                          ? 'Use my location'
                          : 'Update my location',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Your location stays on this phone.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: c.subtle),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.c, this.icon, this.text);
  final AppColors c;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: c.card,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        Icon(icon, color: c.missed),
        const SizedBox(width: 12),
        Expanded(
          child: Text(text, style: TextStyle(fontSize: 14, color: c.text)),
        ),
      ],
    ),
  );
}

class _DialPainter extends CustomPainter {
  const _DialPainter(
    this.c, {
    required this.heading,
    required this.qibla,
    required this.aligned,
  });
  final AppColors c;
  final double heading;
  final double qibla;
  final bool aligned;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final ring = r - 18;
    canvas.translate(r, r);

    // the mark at the top: where the phone points
    canvas.drawPath(
      Path()
        ..moveTo(0, -ring - 2)
        ..lineTo(-9, -r)
        ..lineTo(9, -r)
        ..close(),
      Paint()..color = c.accent,
    );
    canvas.drawCircle(Offset.zero, ring - 3, Paint()..color = c.card);
    canvas.drawCircle(
      Offset.zero,
      ring - 3,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = aligned ? 6 : 2
        ..color = aligned ? c.accent : c.line,
    );

    canvas.rotate(-heading * pi / 180);
    for (var d = 0; d < 360; d += 15) {
      canvas.save();
      canvas.rotate(d * pi / 180);
      final big = d % 90 == 0;
      canvas.drawLine(
        Offset(0, -ring + 12),
        Offset(0, -ring + (big ? 24 : 18)),
        Paint()
          ..strokeWidth = big ? 2.5 : 1.5
          ..color = big ? c.subtle : c.faint,
      );
      if (big) {
        final t = TextPainter(
          text: TextSpan(
            text: const ['N', 'E', 'S', 'W'][d ~/ 90],
            style: TextStyle(
              fontFamily: 'Roboto',
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: d == 0 ? c.text : c.subtle,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        t.paint(canvas, Offset(-t.width / 2, -ring + 28));
      }
      canvas.restore();
    }

    // the needle, with the Kaaba at its end
    canvas.rotate(qibla * pi / 180);
    canvas.drawLine(
      Offset.zero,
      Offset(0, -ring + 82),
      Paint()
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..color = c.accent,
    );
    final box = Rect.fromCenter(
      center: Offset(0, -ring + 66),
      width: 32,
      height: 32,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(5)),
      Paint()..color = const Color(0xFF1B2630),
    );
    canvas.drawRect(
      Rect.fromLTWH(box.left, box.top + 8, box.width, 5),
      Paint()..color = const Color(0xFFE3AE74),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(5)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = c.accent,
    );
    canvas.drawCircle(Offset.zero, 8, Paint()..color = c.accent);
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.heading != heading ||
      old.qibla != qibla ||
      old.aligned != aligned ||
      old.c != c;
}
