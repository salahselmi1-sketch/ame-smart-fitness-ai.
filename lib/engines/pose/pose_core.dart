// AME Pose Analysis Engine — pure Dart core (no Flutter / ML Kit imports).
// Input: 2D landmarks (image coordinates, y grows downward) + likelihood.
// The ML Kit adapter (pose_engine.dart) converts detector output to [Pose].
// Results are visual ESTIMATES of movement, not a medical assessment.
import 'dart:math' as math;

class Landmark {
  final double x, y, likelihood;
  const Landmark(this.x, this.y, [this.likelihood = 1.0]);
}

typedef Pose = Map<String, Landmark>;

const double minLikelihood = 0.5;

bool visible(Pose p, List<String> names) => names.every(
    (n) => p[n] != null && p[n]!.likelihood >= minLikelihood);

/// Angle ABC in degrees (0..180).
double angleDeg(Landmark a, Landmark b, Landmark c) {
  final v1x = a.x - b.x, v1y = a.y - b.y;
  final v2x = c.x - b.x, v2y = c.y - b.y;
  final n1 = math.sqrt(v1x * v1x + v1y * v1y);
  final n2 = math.sqrt(v2x * v2x + v2y * v2y);
  if (n1 == 0 || n2 == 0) return 0;
  var cos = (v1x * v2x + v1y * v2y) / (n1 * n2);
  cos = cos.clamp(-1.0, 1.0).toDouble();
  return math.acos(cos) * 180 / math.pi;
}

/// Angle of segment (from -> to) relative to vertical (0 = vertical), degrees.
double angleFromVertical(Landmark from, Landmark to) {
  final dx = to.x - from.x, dy = to.y - from.y;
  return math.atan2(dx.abs(), dy.abs()) * 180 / math.pi;
}

/// Angle of segment relative to horizontal (signed, degrees). Used for tilt.
double tiltDeg(Landmark left, Landmark right) {
  return math.atan2(right.y - left.y, right.x - left.x) * 180 / math.pi;
}

/// Angle for a joint triplet on one side, or null if not visible.
double? sideAngle(Pose p, String side, List<String> joints) {
  final names = joints.map((j) => '${side}_$j').toList();
  if (!visible(p, names)) return null;
  return angleDeg(p[names[0]]!, p[names[1]]!, p[names[2]]!);
}

/// Mean of visible sides (null if none visible).
double? jointAngle(Pose p, List<String> joints) {
  final l = sideAngle(p, 'left', joints);
  final r = sideAngle(p, 'right', joints);
  if (l != null && r != null) return (l + r) / 2;
  return l ?? r;
}

Landmark? _mid(Pose p, String a, String b) {
  final la = p[a], lb = p[b];
  if (la == null || lb == null) return null;
  if (la.likelihood < minLikelihood || lb.likelihood < minLikelihood) {
    return la.likelihood >= minLikelihood ? la : (lb.likelihood >= minLikelihood ? lb : null);
  }
  return Landmark((la.x + lb.x) / 2, (la.y + lb.y) / 2,
      math.min(la.likelihood, lb.likelihood));
}

/// Fault checks. Returns true when the fault is present in this frame,
/// false when absent, null when it cannot be evaluated (landmarks hidden).
typedef FaultCheck = bool? Function(Pose p, Map<String, dynamic> params);

final Map<String, FaultCheck> faultChecks = {
  // Knees collapse inward: knee width < ratio × ankle width (front view).
  'knee_valgus': (p, prm) {
    if (!visible(p, ['left_knee', 'right_knee', 'left_ankle', 'right_ankle'])) {
      return null;
    }
    final kw = (p['left_knee']!.x - p['right_knee']!.x).abs();
    final aw = (p['left_ankle']!.x - p['right_ankle']!.x).abs();
    if (aw < 1e-6) return null;
    return kw / aw < (prm['ratio'] as num? ?? 0.8);
  },
  // Excessive trunk inclination from vertical (shoulder-mid → hip-mid).
  'trunk_lean': (p, prm) {
    final s = _mid(p, 'left_shoulder', 'right_shoulder');
    final h = _mid(p, 'left_hip', 'right_hip');
    if (s == null || h == null) return null;
    return angleFromVertical(h, s) > (prm['max_deg'] as num? ?? 45);
  },
  // Hip below the shoulder–ankle line (push-up / plank).
  'hip_sag': (p, prm) => _bodyLine(p, prm, sag: true),
  // Hip above the shoulder–ankle line.
  'hip_pike': (p, prm) => _bodyLine(p, prm, sag: false),
  // Upper arm swings away from torso (curl): shoulder→elbow from vertical.
  'elbow_drift': (p, prm) {
    for (final s in ['left', 'right']) {
      if (visible(p, ['${s}_shoulder', '${s}_elbow'])) {
        if (angleFromVertical(p['${s}_shoulder']!, p['${s}_elbow']!) >
            (prm['max_deg'] as num? ?? 30)) {
          return true;
        }
        return false;
      }
    }
    return null;
  },
  // Left/right difference of the primary joint angle (front view).
  'asymmetry': (p, prm) {
    final joints = (prm['joints'] as List).cast<String>();
    final l = sideAngle(p, 'left', joints);
    final r = sideAngle(p, 'right', joints);
    if (l == null || r == null) return null;
    return (l - r).abs() > (prm['max_deg'] as num? ?? 15);
  },
  // Shoulders not level (front view), e.g. during presses/raises.
  'shoulder_tilt': (p, prm) {
    if (!visible(p, ['left_shoulder', 'right_shoulder'])) return null;
    final t = tiltDeg(p['left_shoulder']!, p['right_shoulder']!).abs();
    final tilt = t > 90 ? 180 - t : t;
    return tilt > (prm['max_deg'] as num? ?? 8);
  },
};

bool? _bodyLine(Pose p, Map<String, dynamic> prm, {required bool sag}) {
  for (final s in ['left', 'right']) {
    final names = ['${s}_shoulder', '${s}_hip', '${s}_ankle'];
    if (!visible(p, names)) continue;
    final sh = p[names[0]]!, hip = p[names[1]]!, an = p[names[2]]!;
    final ang = angleDeg(sh, hip, an);
    if (ang >= (prm['min_deg'] as num? ?? 160)) return false;
    // y of the shoulder–ankle line at hip.x
    final dx = an.x - sh.x;
    if (dx.abs() < 1e-6) return false;
    final lineY = sh.y + (an.y - sh.y) * (hip.x - sh.x) / dx;
    final below = hip.y > lineY; // image y grows downward
    return sag ? below : !below;
  }
  return null;
}

// ---------------------------------------------------------------------------

class FaultRule {
  final String code;
  final String severity; // 'major' pauses counting, 'minor' cues only
  final Map<String, dynamic> params;
  final String phase; // 'active' (during movement) or 'always'
  const FaultRule(this.code, this.severity, this.params, this.phase);
  factory FaultRule.fromJson(Map<String, dynamic> j) => FaultRule(
        j['code'] as String,
        j['severity'] as String? ?? 'minor',
        Map<String, dynamic>.from(j['params'] as Map? ?? {}),
        j['phase'] as String? ?? 'active',
      );
}

class ExerciseRule {
  final String id;
  final String type; // 'reps' | 'hold'
  final List<String> joints; // e.g. ['hip','knee','ankle']
  final String direction; // 'decrease' | 'increase'
  final double start; // angle at start position
  final double target; // angle that must be reached for a valid rep
  final double minRepSeconds;
  final List<double> holdRange; // for hold type [min,max]
  final List<FaultRule> faults;
  const ExerciseRule({
    required this.id,
    required this.type,
    required this.joints,
    this.direction = 'decrease',
    this.start = 160,
    this.target = 100,
    this.minRepSeconds = 1.0,
    this.holdRange = const [0, 180],
    this.faults = const [],
  });
  factory ExerciseRule.fromJson(String id, Map<String, dynamic> j) =>
      ExerciseRule(
        id: id,
        type: j['type'] as String? ?? 'reps',
        joints: (j['joints'] as List).cast<String>(),
        direction: j['direction'] as String? ?? 'decrease',
        start: (j['start'] as num? ?? 160).toDouble(),
        target: (j['target'] as num? ?? 100).toDouble(),
        minRepSeconds: (j['min_rep_s'] as num? ?? 1.0).toDouble(),
        holdRange: ((j['hold_range'] as List?) ?? const [0, 180])
            .map((e) => (e as num).toDouble())
            .toList(),
        faults: ((j['faults'] as List?) ?? const [])
            .map((e) => FaultRule.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

enum CoachState { waitingStart, active, pausedFault, pausedLowConfidence }

class RepRecord {
  final int index;
  final double durationS;
  final double romDeg;
  final double velocityDegS;
  final int quality; // 0..100
  final List<String> faults;
  const RepRecord(this.index, this.durationS, this.romDeg, this.velocityDegS,
      this.quality, this.faults);
  Map<String, dynamic> toJson() => {
        'index': index,
        'duration_s': durationS,
        'rom_deg': romDeg,
        'velocity_deg_s': velocityDegS,
        'quality': quality,
        'faults': faults,
      };
}

class FrameResult {
  final CoachState state;
  final int reps;
  final double holdSeconds;
  final double? angle;
  final List<String> events; // 'rep', 'partial', 'fault:<code>', 'paused_fault', 'low_confidence', 'resumed_visibility', 'ready'
  const FrameResult(this.state, this.reps, this.holdSeconds, this.angle, this.events);
}

/// Deterministic rep counter / form checker. Mirrored 1:1 by
/// reference/ame_ref/rep_counter.py and verified with shared vectors.
class RepCounter {
  final ExerciseRule rule;
  static const double hysteresis = 5.0;
  static const double emaAlpha = 0.5;
  static const int faultPersistFrames = 3;
  static const int lowConfFrames = 8;
  static const int recoverFrames = 3;

  CoachState state = CoachState.waitingStart;
  int reps = 0;
  int partials = 0;
  double holdSeconds = 0;
  double _holdRaw = 0; // unrounded accumulator (rounding each frame drifts)
  final List<RepRecord> repLog = [];
  final Map<String, int> faultTotals = {};
  final List<String> faultEventLog = []; // "code@ms"

  double? _ema;
  bool _moving = false;
  bool _reached = false;
  int _repStartMs = 0;
  double _repStartAngle = 0;
  double _extreme = 0;
  final Set<String> _repFaults = {};
  final Map<String, int> _persist = {};
  int _lowConf = 0;
  int _visibleRun = 0;
  int? _lastMs;
  CoachState _beforeLowConf = CoachState.waitingStart;

  RepCounter(this.rule);

  double get _s => rule.direction == 'decrease' ? 1.0 : -1.0;

  /// User pressed "continue" (or said it) after correcting a major fault.
  /// The interrupted rep is discarded and the start position is re-checked.
  void resume() {
    if (state == CoachState.pausedFault) {
      state = CoachState.waitingStart;
      _moving = false;
      _reached = false;
      _repFaults.clear();
      _persist.clear();
    }
  }

  FrameResult process(int tMs, Pose pose) {
    final events = <String>[];
    final dt = _lastMs == null ? 0.0 : (tMs - _lastMs!) / 1000.0;
    _lastMs = tMs;

    final raw = jointAngle(pose, rule.joints);
    if (raw == null) {
      _visibleRun = 0;
      _lowConf++;
      if (_lowConf >= lowConfFrames &&
          state != CoachState.pausedLowConfidence) {
        _beforeLowConf =
            state == CoachState.pausedFault ? CoachState.pausedFault : CoachState.waitingStart;
        state = CoachState.pausedLowConfidence;
        _moving = false;
        _reached = false;
        _repFaults.clear();
        _persist.clear();
        events.add('low_confidence');
      }
      return FrameResult(state, reps, holdSeconds, null, events);
    }
    _lowConf = 0;
    if (state == CoachState.pausedLowConfidence) {
      _visibleRun++;
      if (_visibleRun < recoverFrames) {
        return FrameResult(state, reps, holdSeconds, null, events);
      }
      state = _beforeLowConf;
      _ema = null;
      events.add('resumed_visibility');
    }

    _ema = _ema == null ? raw : emaAlpha * raw + (1 - emaAlpha) * _ema!;
    final a = _ema!;

    if (state == CoachState.pausedFault) {
      return FrameResult(state, reps, holdSeconds, a, events);
    }

    if (rule.type == 'hold') {
      _processHold(pose, a, dt, tMs, events);
      return FrameResult(state, reps, holdSeconds, a, events);
    }

    final s = _s;
    // Waiting for start position
    if (state == CoachState.waitingStart) {
      if (s * a >= s * rule.start) {
        state = CoachState.active;
        _moving = false;
        events.add('ready');
      }
      return FrameResult(state, reps, holdSeconds, a, events);
    }

    // Active
    if (!_moving) {
      if (s * a < s * rule.start - hysteresis) {
        _moving = true;
        _reached = false;
        _repStartMs = tMs;
        _repStartAngle = a;
        _extreme = a;
        _repFaults.clear();
        _persist.clear();
      }
    }
    if (_moving) {
      if (s * a < s * _extreme) _extreme = a;
      if (s * a <= s * rule.target) _reached = true;
      _checkFaults(pose, tMs, events, active: true);
      if (state == CoachState.pausedFault) {
        return FrameResult(state, reps, holdSeconds, a, events);
      }
      if (s * a >= s * rule.start) {
        final dur = (tMs - _repStartMs) / 1000.0;
        final rom = (_repStartAngle - _extreme).abs() +
            (a - _extreme).abs(); // down + up
        final romOneWay = rom / 2;
        if (_reached) {
          if (dur < rule.minRepSeconds) _repFaults.add('too_fast');
          reps++;
          var q = 100;
          for (final f in _repFaults) {
            final fr = rule.faults.where((x) => x.code == f);
            q -= (fr.isNotEmpty && fr.first.severity == 'major') ? 40 : 15;
          }
          final vel = dur > 0 ? romOneWay * 2 / dur : 0.0;
          repLog.add(RepRecord(reps, _r2(dur), _r2(romOneWay), _r2(vel),
              q.clamp(0, 100).toInt(), _repFaults.toList()..sort()));
          if (_repFaults.contains('too_fast')) {
            faultTotals['too_fast'] = (faultTotals['too_fast'] ?? 0) + 1;
            events.add('fault:too_fast');
          }
          events.add('rep');
        } else {
          partials++;
          faultTotals['incomplete_rom'] = (faultTotals['incomplete_rom'] ?? 0) + 1;
          events.add('partial');
          events.add('fault:incomplete_rom');
        }
        _moving = false;
      }
    } else {
      _checkFaults(pose, tMs, events, active: false);
    }
    return FrameResult(state, reps, holdSeconds, a, events);
  }

  void _processHold(Pose pose, double a, double dt, int tMs, List<String> events) {
    if (state == CoachState.waitingStart) {
      if (a >= rule.holdRange[0] && a <= rule.holdRange[1]) {
        state = CoachState.active;
        events.add('ready');
      }
      return;
    }
    _checkFaults(pose, tMs, events, active: true);
    if (state == CoachState.pausedFault) return;
    if (a >= rule.holdRange[0] && a <= rule.holdRange[1]) {
      _holdRaw += dt;
      holdSeconds = _r2(_holdRaw);
    }
  }

  void _checkFaults(Pose pose, int tMs, List<String> events, {required bool active}) {
    for (final f in rule.faults) {
      if (f.phase == 'active' && !active) continue;
      final check = faultChecks[f.code];
      if (check == null) continue;
      final res = check(pose, f.params);
      if (res == true) {
        _persist[f.code] = (_persist[f.code] ?? 0) + 1;
        if (_persist[f.code] == faultPersistFrames && !_repFaults.contains(f.code)) {
          _repFaults.add(f.code);
          faultTotals[f.code] = (faultTotals[f.code] ?? 0) + 1;
          faultEventLog.add('${f.code}@$tMs');
          events.add('fault:${f.code}');
          if (f.severity == 'major') {
            state = CoachState.pausedFault;
            events.add('paused_fault');
            _moving = false;
            _reached = false;
            return;
          }
        }
      } else {
        _persist[f.code] = 0;
      }
    }
  }

  static double _r2(double v) => (v * 100).roundToDouble() / 100;

  Map<String, dynamic> summary() => {
        'exercise': rule.id,
        'reps': reps,
        'partials': partials,
        'hold_s': holdSeconds,
        'avg_quality': repLog.isEmpty
            ? null
            : (repLog.map((r) => r.quality).reduce((a, b) => a + b) / repLog.length)
                .round(),
        'faults': faultTotals,
        'rep_log': repLog.map((r) => r.toJson()).toList(),
      };
}
