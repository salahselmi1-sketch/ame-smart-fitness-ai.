// Interactive 2D anatomical map (front / back). Regions are ellipses in a
// normalised 1×2 canvas; tapping hit-tests them in reverse paint order.
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../widgets/common.dart';
import 'library_screens.dart';

class MuscleRegion {
  final String id;
  final bool front;
  final double cx, cy, rx, ry; // x in 0..1, y in 0..2 (canvas width units)
  const MuscleRegion(this.id, this.front, this.cx, this.cy, this.rx, this.ry);
  bool hit(Offset p) {
    final dx = (p.dx - cx) / rx, dy = (p.dy - cy) / ry;
    return dx * dx + dy * dy <= 1.0;
  }
}

List<MuscleRegion> _pair(String id, bool front, double cx, double cy, double rx, double ry) =>
    [MuscleRegion(id, front, cx, cy, rx, ry), MuscleRegion(id, front, 1 - cx, cy, rx, ry)];

final List<MuscleRegion> muscleRegions = [
  // front
  const MuscleRegion('neck', true, 0.5, 0.235, 0.05, 0.035),
  ..._pair('shoulders', true, 0.30, 0.31, 0.075, 0.06),
  const MuscleRegion('chest', true, 0.5, 0.385, 0.14, 0.07),
  ..._pair('biceps', true, 0.245, 0.46, 0.045, 0.08),
  ..._pair('forearms', true, 0.215, 0.62, 0.04, 0.08),
  ..._pair('hands', true, 0.20, 0.76, 0.04, 0.045),
  const MuscleRegion('abs', true, 0.5, 0.56, 0.075, 0.11),
  ..._pair('obliques', true, 0.385, 0.56, 0.035, 0.09),
  const MuscleRegion('pelvis', true, 0.5, 0.725, 0.12, 0.04),
  ..._pair('abductors', true, 0.335, 0.78, 0.03, 0.06),
  ..._pair('quads', true, 0.41, 0.95, 0.065, 0.15),
  ..._pair('adductors', true, 0.468, 0.90, 0.024, 0.09),
  ..._pair('calves', true, 0.41, 1.30, 0.045, 0.12),
  ..._pair('feet', true, 0.40, 1.52, 0.05, 0.03),
  // back
  const MuscleRegion('neck', false, 0.5, 0.235, 0.06, 0.04),
  ..._pair('shoulders', false, 0.30, 0.31, 0.075, 0.06),
  const MuscleRegion('upper_back', false, 0.5, 0.40, 0.16, 0.10),
  ..._pair('triceps', false, 0.245, 0.46, 0.045, 0.08),
  ..._pair('forearms', false, 0.215, 0.62, 0.04, 0.08),
  ..._pair('hands', false, 0.20, 0.76, 0.04, 0.045),
  const MuscleRegion('lower_back', false, 0.5, 0.62, 0.10, 0.06),
  ..._pair('glutes', false, 0.42, 0.77, 0.08, 0.07),
  ..._pair('abductors', false, 0.335, 0.74, 0.03, 0.05),
  ..._pair('hamstrings', false, 0.41, 0.98, 0.065, 0.14),
  ..._pair('calves', false, 0.41, 1.30, 0.05, 0.12),
  ..._pair('feet', false, 0.40, 1.52, 0.05, 0.03),
];

class MuscleMapScreen extends StatefulWidget {
  const MuscleMapScreen({super.key});
  @override
  State<MuscleMapScreen> createState() => _MuscleMapScreenState();
}

class _MuscleMapScreenState extends State<MuscleMapScreen> {
  bool front = true;
  String? selected;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'خريطة العضلات التفاعلية', 'Interactive muscle map'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, label: Text(t(context, 'أمامي', 'Front'))),
              ButtonSegment(value: false, label: Text(t(context, 'خلفي', 'Back'))),
            ],
            selected: {front},
            onSelectionChanged: (v) => setState(() => front = v.first),
          ),
        ),
        Expanded(
          child: LayoutBuilder(builder: (c, box) {
            final w = (box.maxHeight / 1.62).clamp(120.0, box.maxWidth);
            return Center(
              child: SizedBox(
                width: w,
                height: w * 1.62,
                child: GestureDetector(
                  onTapUp: (d) {
                    final p = Offset(d.localPosition.dx / w, d.localPosition.dy / w);
                    final regs = muscleRegions.where((r) => r.front == front).toList().reversed;
                    for (final r in regs) {
                      if (r.hit(p)) {
                        setState(() => selected = r.id);
                        _showMuscle(context, r.id);
                        return;
                      }
                    }
                  },
                  child: Semantics(
                    label: t(context, 'نموذج الجسم، اضغط على عضلة', 'Body model, tap a muscle'),
                    child: CustomPaint(painter: _BodyPainter(front, selected, Theme.of(context).brightness == Brightness.dark)),
                  ),
                ),
              ),
            );
          }),
        ),
        SizedBox(
          height: 48,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
            for (final m in s.muscles.where((m) => (front ? m['view_front'] : m['view_back']) == true))
              Padding(
                padding: const EdgeInsets.all(4),
                child: ChoiceChip(
                  label: Text(isAr(context) ? m['name_ar'] as String : (m['name_en'] as String).split(' (').first),
                  selected: selected == m['id'],
                  onSelected: (_) {
                    setState(() => selected = m['id'] as String);
                    _showMuscle(context, m['id'] as String);
                  },
                ),
              ),
          ]),
        ),
        const SizedBox(height: 8),
      ]),
    );
  }

  void _showMuscle(BuildContext context, String id) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.95,
        builder: (c, sc) => MuscleDetail(id: id, controller: sc),
      ),
    );
  }
}

class MuscleDetail extends StatelessWidget {
  final String id;
  final ScrollController? controller;
  const MuscleDetail({super.key, required this.id, this.controller});

  static const homeEquipment = {'none', 'chair', 'wall', 'water_bottles', 'band', 'step', 'ball'};

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final ar = isAr(context);
    final m = s.muscles.firstWhere((x) => x['id'] == id, orElse: () => {'id': id, 'name_ar': id, 'name_en': id});
    List<String> l(String k) => ((m[k] as List?) ?? const []).map((e) => '$e').toList();
    bool targets(Map<String, dynamic> e, {bool secondary = false}) =>
        (e['primary'] as List).contains(id) || (secondary && ((e['secondary'] as List?) ?? const []).contains(id));
    final strengthen = s.exercises.where((e) => e['category'] != 'stretch' && targets(e)).toList()
      ..sort((a, b) => (a['level'] as int).compareTo(b['level'] as int));
    final stretches = s.exercises.where((e) => e['category'] == 'stretch' && targets(e, secondary: true)).toList();
    final home = strengthen.where((e) => (e['equipment'] as List).every(homeEquipment.contains)).toList();
    final eq = <String>{for (final e in strengthen) ...(e['equipment'] as List).cast<String>()};
    final levels = strengthen.map((e) => e['level'] as int).toList();
    String name(String mid) {
      final x = s.muscles.where((y) => y['id'] == mid);
      return x.isEmpty ? mid : (ar ? x.first['name_ar'] : x.first['name_en']) as String;
    }

    Widget exList(List<Map<String, dynamic>> l) => Wrap(spacing: 6, runSpacing: 6, children: [
          for (final e in l)
            ActionChip(
              avatar: Icon(e['camera_rule'] != null ? Icons.videocam : Icons.play_circle_outline, size: 16),
              label: Text(s.exName(context, e['id'] as String)),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExerciseDetailScreen(ex: e))),
            ),
          if (l.isEmpty) const Text('—'),
        ]);

    return ListView(controller: controller, padding: const EdgeInsets.all(16), children: [
      Text(m['name_ar'] as String, style: Theme.of(context).textTheme.headlineSmall),
      Text(m['name_en'] as String, style: Theme.of(context).textTheme.titleSmall),
      const Divider(),
      _kv(context, t(context, 'الموقع التشريحي', 'Location'), (ar ? m['location_ar'] : m['location_en'])?.toString() ?? '—'),
      _kv(context, t(context, 'الوظيفة', 'Function'), (ar ? m['function_ar'] : m['function_en'])?.toString() ?? '—'),
      _kv(context, t(context, 'الحركات التي تشارك فيها', 'Movements'), l('movements_ar').join('، ')),
      _kv(context, t(context, 'العضلات المساعدة', 'Assisting muscles'), l('assisting').map(name).join('، ')),
      _kv(context, t(context, 'مستوى الصعوبة', 'Difficulty'),
          levels.isEmpty ? '—' : '${levels.reduce((a, b) => a < b ? a : b)}–${levels.reduce((a, b) => a > b ? a : b)} / 3'),
      _kv(context, t(context, 'المعدات المطلوبة', 'Equipment'), eq.map((e) => opt(context, equipmentOptions, e)).join('، ')),
      const SizedBox(height: 8),
      Text(t(context, 'تمارين التقوية', 'Strengthening exercises'), style: Theme.of(context).textTheme.titleMedium),
      exList(strengthen),
      const SizedBox(height: 8),
      Text(t(context, 'تمارين الإطالة', 'Stretches'), style: Theme.of(context).textTheme.titleMedium),
      exList(stretches),
      const SizedBox(height: 8),
      Text(t(context, 'البدائل المنزلية', 'Home alternatives'), style: Theme.of(context).textTheme.titleMedium),
      exList(home),
      const SizedBox(height: 8),
      _kv(context, t(context, 'الأخطاء الشائعة', 'Common mistakes'), l('common_errors_ar').map((e) => '• $e').join('\n')),
      _kv(context, t(context, 'الاحتياطات وموانع الاستخدام', 'Precautions'), l('precautions_ar').map((e) => '• $e').join('\n')),
      Text(t(context, 'الرسوم المتحركة متاحة في صفحة كل تمرين.', 'Animations are available on each exercise page.'),
          style: Theme.of(context).textTheme.bodySmall),
    ]);
  }

  Widget _kv(BuildContext c, String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(k, style: Theme.of(c).textTheme.labelLarge?.copyWith(color: AmeColors.green)),
          Text(v.isEmpty ? '—' : v),
        ]),
      );
}

class _BodyPainter extends CustomPainter {
  final bool front;
  final String? selected;
  final bool dark;
  _BodyPainter(this.front, this.selected, this.dark);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    Rect r(double l, double t, double rr, double b) => Rect.fromLTRB(l * w, t * w, rr * w, b * w);
    final body = Paint()..color = dark ? const Color(0xFF1A2E4A) : const Color(0xFFD7E1EC);
    final outline = Paint()
      ..color = AmeColors.green.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final parts = <RRect>[
      RRect.fromRectAndRadius(r(0.32, 0.26, 0.68, 0.76), Radius.circular(0.08 * w)), // torso
      RRect.fromRectAndRadius(r(0.45, 0.19, 0.55, 0.27), Radius.circular(0.03 * w)), // neck
      for (final x in [0.175, 0.715]) RRect.fromRectAndRadius(r(x, 0.27, x + 0.11, 0.80), Radius.circular(0.05 * w)), // arms
      for (final x in [0.335, 0.505]) RRect.fromRectAndRadius(r(x, 0.72, x + 0.16, 1.48), Radius.circular(0.06 * w)), // legs
      for (final x in [0.345, 0.545]) RRect.fromRectAndRadius(r(x, 1.47, x + 0.11, 1.56), Radius.circular(0.03 * w)), // feet
    ];
    for (final p in parts) {
      canvas.drawRRect(p, body);
      canvas.drawRRect(p, outline);
    }
    canvas.drawCircle(Offset(0.5 * w, 0.12 * w), 0.075 * w, body);
    canvas.drawCircle(Offset(0.5 * w, 0.12 * w), 0.075 * w, outline);

    for (final m in muscleRegions.where((m) => m.front == front)) {
      final sel = m.id == selected;
      final paint = Paint()..color = (sel ? AmeColors.green : AmeColors.green.withValues(alpha: 0.28));
      final rect = Rect.fromCenter(center: Offset(m.cx * w, m.cy * w), width: m.rx * 2 * w, height: m.ry * 2 * w);
      canvas.drawOval(rect, paint);
      canvas.drawOval(rect, Paint()
        ..color = sel ? Colors.white : AmeColors.green.withValues(alpha: 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = sel ? 2 : 0.8);
    }
    final tp = TextPainter(
        text: TextSpan(text: front ? 'FRONT' : 'BACK', style: TextStyle(color: AmeColors.green.withValues(alpha: 0.5), fontSize: 10)),
        textDirection: TextDirection.ltr)
      ..layout();
    tp.paint(canvas, Offset(4, 4));
  }

  @override
  bool shouldRepaint(covariant _BodyPainter old) => old.front != front || old.selected != selected || old.dark != dark;
}
