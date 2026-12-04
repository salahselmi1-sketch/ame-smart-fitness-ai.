import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../engines/pose/pose_core.dart';

const skeletonEdges = [
  ['left_shoulder', 'right_shoulder'], ['left_hip', 'right_hip'],
  ['left_shoulder', 'left_elbow'], ['left_elbow', 'left_wrist'],
  ['right_shoulder', 'right_elbow'], ['right_elbow', 'right_wrist'],
  ['left_shoulder', 'left_hip'], ['right_shoulder', 'right_hip'],
  ['left_hip', 'left_knee'], ['left_knee', 'left_ankle'],
  ['right_hip', 'right_knee'], ['right_knee', 'right_ankle'],
  ['left_ankle', 'left_foot_index'], ['right_ankle', 'right_foot_index'],
  ['left_ear', 'left_shoulder'], ['right_ear', 'right_shoulder'],
];

/// Draws detected landmarks over the camera preview / photo.
/// Points with low likelihood are drawn dim and are NOT used for analysis.
class SkeletonPainter extends CustomPainter {
  final Pose pose;
  final Size imageSize;
  final bool mirror;
  final bool faultHighlight;
  final List<List<String>> refLines; // optional reference lines (posture)
  SkeletonPainter(this.pose, this.imageSize,
      {this.mirror = false, this.faultHighlight = false, this.refLines = const []});

  Offset _map(Landmark l, Size s) {
    final sx = s.width / imageSize.width, sy = s.height / imageSize.height;
    final scale = math.max(sx, sy); // BoxFit.cover
    final dx = (s.width - imageSize.width * scale) / 2;
    final dy = (s.height - imageSize.height * scale) / 2;
    var x = l.x * scale + dx;
    if (mirror) x = s.width - x;
    return Offset(x, l.y * scale + dy);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (imageSize.width == 0 || pose.isEmpty) return;
    final good = Paint()
      ..color = faultHighlight ? AmeColors.red : AmeColors.green
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final dim = Paint()
      ..color = Colors.white24
      ..strokeWidth = 2;
    for (final e in skeletonEdges) {
      final a = pose[e[0]], b = pose[e[1]];
      if (a == null || b == null) continue;
      final ok = a.likelihood >= minLikelihood && b.likelihood >= minLikelihood;
      canvas.drawLine(_map(a, size), _map(b, size), ok ? good : dim);
    }
    for (final l in pose.values) {
      canvas.drawCircle(_map(l, size), l.likelihood >= minLikelihood ? 5 : 3,
          Paint()..color = l.likelihood >= minLikelihood ? Colors.white : Colors.white24);
    }
    final ref = Paint()
      ..color = AmeColors.amber
      ..strokeWidth = 2;
    for (final r in refLines) {
      final a = pose[r[0]], b = pose[r[1]];
      if (a == null || b == null) continue;
      final pa = _map(a, size), pb = _map(b, size);
      final dir = (pb - pa);
      canvas.drawLine(pa - dir * 0.6, pb + dir * 0.6, ref);
    }
  }

  @override
  bool shouldRepaint(covariant SkeletonPainter old) => true;
}

/// Illustrative stick-figure animation driven by keyframes of joint angles
/// from the exercise library (not a recorded video).
class StickFigure extends StatefulWidget {
  final List<Map<String, dynamic>> keyframes;
  final String rule;
  const StickFigure({super.key, required this.keyframes, required this.rule});
  @override
  State<StickFigure> createState() => _StickFigureState();
}

class _StickFigureState extends State<StickFigure> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: Duration(milliseconds: 1400 * widget.keyframes.length))
        ..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Map<String, double> _at(double t) {
    final k = widget.keyframes;
    if (k.length < 2) return k.first.map((a, b) => MapEntry(a, (b as num).toDouble()));
    final seg = t * (k.length - 1);
    final i = seg.floor().clamp(0, k.length - 2).toInt();
    final f = Curves.easeInOut.transform(seg - i);
    final a = k[i], b = k[i + 1];
    return {
      for (final key in a.keys)
        key: (a[key] as num).toDouble() + (((b[key] ?? a[key]) as num).toDouble() - (a[key] as num).toDouble()) * f
    };
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 1.3,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) => CustomPaint(painter: _StickPainter(_at(_c.value), widget.rule)),
        ),
      );
}

class _StickPainter extends CustomPainter {
  final Map<String, double> a;
  final String rule;
  _StickPainter(this.a, this.rule);
  double _r(double d) => d * math.pi / 180;

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = AmeColors.green
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    final floor = Paint()
      ..color = Colors.white24
      ..strokeWidth = 2;
    final u = s.height / 7;
    canvas.drawLine(Offset(0, s.height - 6), Offset(s.width, s.height - 6), floor);
    final horizontal = rule == 'push_up' || rule == 'plank';
    if (horizontal) {
      // body line pivoting on toes; elbow angle drives shoulder height
      final elbow = a['elbow'] ?? 175;
      final toe = Offset(s.width * 0.85, s.height - 8);
      final armLen = u * 1.6;
      final shoulderH = rule == 'plank' ? u * 0.9 : armLen * math.sin(_r(elbow / 2)) * 1.05;
      final shoulder = Offset(s.width * 0.25, s.height - 8 - shoulderH);
      final hip = Offset.lerp(shoulder, toe, 0.45)!;
      canvas.drawLine(shoulder, toe, p);
      canvas.drawCircle(shoulder + Offset(-u * 0.45, -u * 0.15), u * 0.3, p..style = PaintingStyle.stroke);
      p.style = PaintingStyle.fill;
      final hand = Offset(shoulder.dx, s.height - 8);
      final elbowPt = Offset(shoulder.dx + u * 0.35 * math.cos(_r(elbow / 2)), (shoulder.dy + hand.dy) / 2);
      canvas.drawLine(shoulder, elbowPt, p);
      canvas.drawLine(elbowPt, hand, p);
      canvas.drawCircle(hip, 3, p);
      return;
    }
    if (rule == 'glute_bridge') {
      final hipA = a['hip'] ?? 150;
      final shoulder = Offset(s.width * 0.2, s.height - 10);
      final knee = Offset(s.width * 0.65, s.height - u * 1.4);
      final foot = Offset(s.width * 0.75, s.height - 8);
      final lift = (hipA - 120) / 55;
      final hip = Offset(s.width * 0.45, s.height - 10 - u * 1.2 * lift.clamp(0.0, 1.0));
      canvas.drawLine(shoulder, hip, p);
      canvas.drawLine(hip, knee, p);
      canvas.drawLine(knee, foot, p);
      canvas.drawCircle(shoulder + Offset(-u * 0.4, -u * 0.1), u * 0.3, p..style = PaintingStyle.stroke);
      return;
    }
    // Standing figures (side view)
    final knee = a['knee'] ?? 175, hip = a['hip'] ?? 175, trunk = a['trunk'] ?? 5;
    final ankle = Offset(s.width * 0.5, s.height - 8);
    final shin = u * 1.6, thigh = u * 1.6, torso = u * 2.0;
    final kneePt = ankle + Offset(math.sin(_r((180 - knee) / 2)) * shin, -math.cos(_r((180 - knee) / 2)) * shin);
    final thighDir = _r(180 - (180 - knee) / 2 - (180 - knee));
    final hipPt = kneePt + Offset(math.cos(thighDir) * thigh * -1, -math.sin(thighDir).abs() * thigh);
    final tr = _r(trunk == 5 && hip < 170 ? (180 - hip) * 0.6 : trunk);
    final shoulder = hipPt + Offset(math.sin(tr) * torso, -math.cos(tr) * torso);
    canvas.drawLine(ankle, kneePt, p);
    canvas.drawLine(kneePt, hipPt, p);
    canvas.drawLine(hipPt, shoulder, p);
    canvas.drawCircle(shoulder + Offset(0, -u * 0.45), u * 0.35, Paint()
      ..color = AmeColors.green
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5);
    // arms
    final elbowA = a['elbow'] ?? 170;
    final armA = a['arm'] ?? (rule == 'squat' || rule == 'sit_to_stand' ? 90 : 10);
    final up = u * 1.2;
    final elbowPt = shoulder + Offset(math.sin(_r(armA)) * up, math.cos(_r(armA)) * up);
    final fore = _r(armA + (180 - elbowA));
    final wrist = elbowPt + Offset(math.sin(fore) * up, math.cos(fore) * up);
    canvas.drawLine(shoulder, elbowPt, p);
    canvas.drawLine(elbowPt, wrist, p);
    canvas.drawLine(ankle, ankle + Offset(u * 0.5, 0), p);
  }

  @override
  bool shouldRepaint(covariant _StickPainter o) => true;
}
