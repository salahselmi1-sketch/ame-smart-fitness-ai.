// Posture estimation from a single still pose (front or side view).
// Indicators only — NOT a diagnosis of spinal or joint deformity.
import 'pose_core.dart';

class PostureIndicator {
  final String code;
  final double? value; // degrees (or ratio)
  final String status; // 'ok' | 'notice' | 'unavailable'
  final double threshold;
  const PostureIndicator(this.code, this.value, this.status, this.threshold);
  Map<String, dynamic> toJson() =>
      {'code': code, 'value': value, 'status': status, 'threshold': threshold};
}

double _absTilt(Landmark l, Landmark r) {
  final t = tiltDeg(l, r).abs();
  return t > 90 ? 180 - t : t;
}

double _r1(double v) => (v * 10).roundToDouble() / 10;

/// Front view: shoulder level, pelvis level, knee alignment (hip-knee-ankle),
/// trunk lateral lean, weight-shift (mid-hip vs mid-ankle offset).
List<PostureIndicator> analyzeFront(Pose p) {
  final out = <PostureIndicator>[];
  PostureIndicator ind(String code, double? v, double th) => PostureIndicator(
      code, v == null ? null : _r1(v), v == null ? 'unavailable' : (v > th ? 'notice' : 'ok'), th);

  out.add(ind(
      'shoulder_level',
      visible(p, ['left_shoulder', 'right_shoulder'])
          ? _absTilt(p['left_shoulder']!, p['right_shoulder']!)
          : null,
      3));
  out.add(ind(
      'pelvis_level',
      visible(p, ['left_hip', 'right_hip']) ? _absTilt(p['left_hip']!, p['right_hip']!) : null,
      3));
  for (final s in ['left', 'right']) {
    final a = sideAngle(p, s, ['hip', 'knee', 'ankle']);
    out.add(ind('${s}_knee_alignment', a == null ? null : (180 - a), 10));
  }
  if (visible(p, ['left_shoulder', 'right_shoulder', 'left_hip', 'right_hip'])) {
    final sm = Landmark((p['left_shoulder']!.x + p['right_shoulder']!.x) / 2,
        (p['left_shoulder']!.y + p['right_shoulder']!.y) / 2);
    final hm = Landmark(
        (p['left_hip']!.x + p['right_hip']!.x) / 2, (p['left_hip']!.y + p['right_hip']!.y) / 2);
    out.add(ind('trunk_lateral_lean', angleFromVertical(hm, sm), 3));
  } else {
    out.add(ind('trunk_lateral_lean', null, 3));
  }
  if (visible(p, ['left_hip', 'right_hip', 'left_ankle', 'right_ankle'])) {
    final hx = (p['left_hip']!.x + p['right_hip']!.x) / 2;
    final ax = (p['left_ankle']!.x + p['right_ankle']!.x) / 2;
    final width = (p['left_hip']!.x - p['right_hip']!.x).abs();
    out.add(ind('weight_shift_ratio', width == 0 ? null : (hx - ax).abs() / width, 0.15));
  } else {
    out.add(ind('weight_shift_ratio', null, 0.15));
  }
  return out;
}

/// Side view: forward head (ear ahead of shoulder, angle from vertical),
/// trunk inclination (hip→shoulder), knee hyperextension/flexion.
List<PostureIndicator> analyzeSide(Pose p) {
  final out = <PostureIndicator>[];
  PostureIndicator ind(String code, double? v, double th) => PostureIndicator(
      code, v == null ? null : _r1(v), v == null ? 'unavailable' : (v > th ? 'notice' : 'ok'), th);
  String? side;
  for (final s in ['left', 'right']) {
    if (visible(p, ['${s}_ear', '${s}_shoulder', '${s}_hip'])) {
      side = s;
      break;
    }
  }
  if (side == null) {
    return [
      ind('forward_head', null, 15),
      ind('trunk_inclination', null, 5),
      ind('knee_extension_deviation', null, 8),
    ];
  }
  out.add(ind('forward_head', angleFromVertical(p['${side}_shoulder']!, p['${side}_ear']!), 15));
  out.add(ind('trunk_inclination', angleFromVertical(p['${side}_hip']!, p['${side}_shoulder']!), 5));
  final k = sideAngle(p, side, ['hip', 'knee', 'ankle']);
  out.add(ind('knee_extension_deviation', k == null ? null : (180 - k), 8));
  return out;
}

/// Max range-of-motion estimate across a sequence of poses for a joint triplet.
double? romMax(List<Pose> frames, List<String> joints, {String side = 'auto'}) {
  double? best;
  for (final f in frames) {
    final a = side == 'auto' ? jointAngle(f, joints) : sideAngle(f, side, joints);
    if (a == null) continue;
    if (best == null || a > best) best = a;
  }
  return best == null ? null : _r1(best);
}

double? romMin(List<Pose> frames, List<String> joints, {String side = 'auto'}) {
  double? best;
  for (final f in frames) {
    final a = side == 'auto' ? jointAngle(f, joints) : sideAngle(f, side, joints);
    if (a == null) continue;
    if (best == null || a < best) best = a;
  }
  return best == null ? null : _r1(best);
}
