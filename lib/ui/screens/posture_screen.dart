// Posture estimation from still photos (front / side / back). The photo is
// analysed on-device and is not stored unless the user chooses to keep it.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/pose/posture.dart';
import '../../services/pose_service.dart';
import '../widgets/common.dart';
import '../widgets/painters.dart';
import 'camera_coach_screen.dart';

const postureLabels = {
  'shoulder_level': ['مستوى الكتفين (ميل)', 'Shoulder level (tilt)'],
  'pelvis_level': ['مستوى الحوض (ميل)', 'Pelvis level (tilt)'],
  'left_knee_alignment': ['محاذاة الركبة اليسرى', 'Left knee alignment'],
  'right_knee_alignment': ['محاذاة الركبة اليمنى', 'Right knee alignment'],
  'trunk_lateral_lean': ['ميل الجذع الجانبي', 'Trunk lateral lean'],
  'weight_shift_ratio': ['توزيع الوزن بين الجانبين', 'Left/right weight shift'],
  'forward_head': ['تقدم وضعية الرأس', 'Forward head'],
  'trunk_inclination': ['ميل الجذع للأمام/الخلف', 'Trunk inclination'],
  'knee_extension_deviation': ['انحراف امتداد الركبة', 'Knee extension deviation'],
};

class PostureScreen extends StatefulWidget {
  const PostureScreen({super.key});
  @override
  State<PostureScreen> createState() => _PostureScreenState();
}

class _PostureScreenState extends State<PostureScreen> {
  final svc = PoseService();
  String view = 'front';
  String? path;
  PoseFrame? frame;
  List<PostureIndicator> result = [];
  bool busy = false;

  @override
  void dispose() {
    svc.dispose();
    super.dispose();
  }

  Future<void> _capture(ImageSource src) async {
    final x = await ImagePicker().pickImage(source: src, imageQuality: 85, maxWidth: 1600);
    if (x == null) return;
    setState(() => busy = true);
    try {
      final f = await svc.analyzeFile(x.path);
      setState(() {
        path = x.path;
        frame = f;
        result = f == null || f.pose.isEmpty ? [] : (view == 'side' ? analyzeSide(f.pose) : analyzeFront(f.pose));
      });
    } finally {
      setState(() => busy = false);
    }
  }

  Future<void> _save() async {
    final s = AppScope.read(context);
    await s.db.addRecord(s.uid, 'posture', {'view': view, 'indicators': result.map((r) => r.toJson()).toList()}, source: 'camera');
    await s.db.addRecord(s.uid, 'test', {
      'test_id': 'posture_assessment',
      'value': result.where((r) => r.status == 'notice').length,
      'unit': 'notices',
      'method': 'camera_photo',
      'view': view,
    });
    if (mounted) toast(context, t(context, 'تم حفظ المؤشرات (دون حفظ الصورة)', 'Indicators saved (photo not stored)'));
  }

  @override
  Widget build(BuildContext context) {
    final refLines = view == 'side'
        ? const [['left_ear', 'left_shoulder'], ['left_shoulder', 'left_hip'], ['left_hip', 'left_ankle']]
        : const [['left_shoulder', 'right_shoulder'], ['left_hip', 'right_hip'], ['left_knee', 'right_knee']];
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'تقييم القوام', 'Posture assessment'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        const Disclaimer(
            ar: 'النتائج مؤشرات حركية تقديرية من صورة واحدة، وليست تشخيصاً لتشوهات العمود الفقري أو المفاصل. قف مستقيماً بملابس مناسبة، والكاميرا على مستوى الحوض.',
            en: 'Results are estimated indicators from a single photo, not a diagnosis of spinal or joint deformity. Stand naturally; camera at hip height.'),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'front', label: Text(t(context, 'أمامي', 'Front'))),
            ButtonSegment(value: 'back', label: Text(t(context, 'خلفي', 'Back'))),
            ButtonSegment(value: 'side', label: Text(t(context, 'جانبي', 'Side'))),
          ],
          selected: {view},
          onSelectionChanged: (v) => setState(() {
            view = v.first;
            result = [];
            frame = null;
            path = null;
          }),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: FilledButton.icon(onPressed: busy ? null : () => _capture(ImageSource.camera), icon: const Icon(Icons.photo_camera), label: Text(t(context, 'التقاط', 'Capture')))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton.icon(onPressed: busy ? null : () => _capture(ImageSource.gallery), icon: const Icon(Icons.photo), label: Text(t(context, 'من المعرض', 'Gallery')))),
        ]),
        if (busy) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
        if (path != null && frame != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: AspectRatio(
              aspectRatio: frame!.imageSize.width / frame!.imageSize.height,
              child: Stack(fit: StackFit.expand, children: [
                Image.file(File(path!), fit: BoxFit.cover),
                CustomPaint(painter: SkeletonPainter(frame!.pose, frame!.imageSize, refLines: refLines)),
              ]),
            ),
          ),
        if (frame != null && frame!.pose.isEmpty)
          Text(t(context, 'لم يُكتشف جسم بوضوح. أعد التصوير بإضاءة أفضل وجسم كامل.', 'No body detected clearly. Retake with better light and full body.')),
        for (final r in result)
          ListTile(
            leading: Icon(
                r.status == 'ok' ? Icons.check_circle : (r.status == 'notice' ? Icons.info : Icons.help_outline),
                color: r.status == 'ok' ? AmeColors.green : (r.status == 'notice' ? AmeColors.amber : Colors.grey)),
            title: Text(opt(context, postureLabels, r.code)),
            subtitle: Text(r.value == null
                ? t(context, 'غير ظاهر بوضوح — لم يُحسب', 'Not clearly visible — not computed')
                : '${r.value}${r.code == 'weight_shift_ratio' ? '' : '°'} (${t(context, 'حد الملاحظة', 'notice threshold')} ${r.threshold})'),
          ),
        if (result.isNotEmpty)
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: Text(t(context, 'حفظ المؤشرات', 'Save indicators'))),
        const Divider(height: 32),
        Text(t(context, 'تحليل الحركة', 'Movement analysis'), style: Theme.of(context).textTheme.titleMedium),
        ListTile(
          leading: const Icon(Icons.chair_alt, color: AmeColors.green),
          title: Text(t(context, 'نمط الجلوس والوقوف (بالكاميرا)', 'Sit-to-stand pattern (camera)')),
          subtitle: Text(t(context, 'عدد التكرارات، المدى، السرعة، الفرق بين الجانبين', 'Reps, range, speed, left/right difference')),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CameraCoachScreen(ruleId: 'sit_to_stand', exerciseId: 'sit_to_stand', sets: 1, targetReps: 5, testMode: true))),
        ),
        ListTile(
          leading: const Icon(Icons.directions_walk, color: AmeColors.green),
          title: Text(t(context, 'نمط المشي (زوايا الركبة للجانبين)', 'Gait (left/right knee angles)')),
          subtitle: Text(t(context, 'تسجيل أقصى/أدنى زاوية للركبة لكل جانب أثناء المشي أمام الكاميرا جانبياً — مؤشر تقديري فقط.',
              'Captures min/max knee angle per side while walking past the camera sideways — estimate only.')),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CameraCoachScreen(ruleId: 'rom:hip,knee,ankle', testMode: true))),
        ),
      ]),
    );
  }
}
