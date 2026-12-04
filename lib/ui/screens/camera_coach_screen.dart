// Live camera coach: on-device pose estimation → RepCounter (pure Dart) →
// visual + voice cues. Camera frames are processed in memory only; nothing is
// recorded or uploaded.
import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/pose/pose_core.dart';
import '../../services/pose_service.dart';
import '../../services/voice_service.dart';
import '../widgets/common.dart';
import '../widgets/painters.dart';
import 'safety_screen.dart';

class CameraExercisePicker extends StatelessWidget {
  const CameraExercisePicker({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final list = s.exercises.where((e) => e['camera_rule'] != null).toList();
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'تمارين مدعومة بالكاميرا', 'Camera-supported exercises'))),
      body: ListView(children: [
        const Disclaimer(
            ar: 'ضع الهاتف ثابتاً على بعد 2–3 أمتار بحيث يظهر الجسم كاملاً وبإضاءة جيدة. التحليل تقديري وليس تشخيصاً طبياً أو ضماناً لسلامة الحركة.',
            en: 'Place the phone steady 2–3 m away with your whole body visible and good lighting. Analysis is an estimate, not a medical assessment or a guarantee of safe movement.'),
        for (final e in list)
          ListTile(
            leading: const Icon(Icons.videocam, color: AmeColors.green),
            title: Text(s.exName(context, e['id'] as String)),
            subtitle: Text('${t(context, 'زاوية التصوير', 'Camera view')}: ${_view(context, s.poseRules, e['camera_rule'] as String)}'),
            enabled: s.restrictions.intersection(((e['contraindications'] as List?) ?? const []).cast<String>().toSet()).isEmpty,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => CameraCoachScreen(ruleId: e['camera_rule'] as String, exerciseId: e['id'] as String, sets: 3, targetReps: 10))),
          ),
      ]),
    );
  }
}

String _view(BuildContext c, Map<String, dynamic> pr, String rule) {
  final v = ((pr['rules'] as Map?)?[rule] as Map?)?['view'] as String? ?? 'side';
  const m = {
    'side': ['جانبي', 'Side'],
    'front': ['أمامي', 'Front'],
    'front_or_side': ['أمامي أو جانبي', 'Front or side'],
  };
  return opt(c, m, v);
}

class CameraCoachScreen extends StatefulWidget {
  final String ruleId; // pose rule id, or 'rom:a,b,c' for range-of-motion capture
  final String? exerciseId;
  final int sets;
  final int? targetReps;
  final int? durationS; // timed tests (e.g. 30-s chair stand)
  final int restS;
  final bool testMode;
  /// false for home-program sessions: the caller stores its own log.
  final bool saveAsWorkout;
  const CameraCoachScreen({
    super.key,
    required this.ruleId,
    this.exerciseId,
    this.sets = 1,
    this.targetReps,
    this.durationS,
    this.restS = 60,
    this.testMode = false,
    this.saveAsWorkout = true,
  });
  @override
  State<CameraCoachScreen> createState() => _CameraCoachScreenState();
}

class _CameraCoachScreenState extends State<CameraCoachScreen> {
  final svc = PoseService();
  final voice = VoiceService();
  StreamSubscription<PoseFrame?>? sub;
  RepCounter? counter;
  PoseFrame? frame;
  FrameResult? fr;
  String? error;
  String? cue;
  bool cueMajor = false;
  int set = 1;
  int? restLeft;
  Timer? restTimer;
  Timer? testTimer;
  int elapsed = 0;
  bool started = false;
  bool finished = false;
  bool front = true;
  final List<Map<String, dynamic>> setSummaries = [];
  // ROM mode
  bool get romMode => widget.ruleId.startsWith('rom:');
  List<String> get romJoints => widget.ruleId.substring(4).split(',');
  double? romLeftMax, romLeftMin, romRightMax, romRightMin, romLive;

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    if (!romMode) {
      final r = (s.poseRules['rules'] as Map)[widget.ruleId] as Map?;
      if (r == null) {
        error = 'rule_not_found:${widget.ruleId}';
      } else {
        counter = RepCounter(ExerciseRule.fromJson(widget.ruleId, Map<String, dynamic>.from(r)));
      }
    }
    if (s.modules['voice'] == true) voice.init(s.locale.languageCode);
    _start();
  }

  Future<void> _start() async {
    try {
      await svc.start(front: front);
      sub = svc.frames.listen(_onFrame);
      if (mounted) setState(() {});
    } on CameraException catch (e) {
      setState(() => error = e.code == 'CameraAccessDenied' ? 'camera_denied' : e.code);
    } catch (e) {
      setState(() => error = e.toString());
    }
  }

  Future<void> _flip() async {
    await sub?.cancel();
    await svc.stop();
    front = !front;
    await _start();
  }

  String _ft(String code) => faultText(context, AppScope.read(context).poseRules, code);

  void _onFrame(PoseFrame? f) {
    if (f == null || finished || restLeft != null) return;
    frame = f;
    if (romMode) {
      final l = sideAngle(f.pose, 'left', romJoints), r = sideAngle(f.pose, 'right', romJoints);
      romLive = jointAngle(f.pose, romJoints);
      double? mx(double? a, double? b) => a == null ? b : (b == null ? a : (a > b ? a : b));
      double? mn(double? a, double? b) => a == null ? b : (b == null ? a : (a < b ? a : b));
      romLeftMax = mx(romLeftMax, l);
      romLeftMin = mn(romLeftMin, l);
      romRightMax = mx(romRightMax, r);
      romRightMin = mn(romRightMin, r);
      setState(() {});
      return;
    }
    final c = counter!;
    final res = c.process(f.tMs, f.pose);
    fr = res;
    for (final ev in res.events) {
      if (ev == 'ready') {
        if (!started) {
          started = true;
          if (widget.durationS != null) _startTestTimer();
        }
        voice.say(voice.lang == 'ar' ? 'ابدأ' : 'Go', key: 'ready');
      } else if (ev == 'rep') {
        voice.say(voice.rep(c.reps), key: 'rep', minGap: Duration.zero);
        HapticFeedback.selectionClick();
        if (widget.targetReps != null && c.reps >= widget.targetReps! && widget.durationS == null) {
          _completeSet();
        }
      } else if (ev.startsWith('fault:')) {
        final code = ev.substring(6);
        cue = _ft(code);
        cueMajor = false;
        voice.say(cue!, key: 'fault_$code', minGap: const Duration(seconds: 6));
      } else if (ev == 'paused_fault') {
        cueMajor = true;
        HapticFeedback.heavyImpact();
        voice.say(voice.paused(), key: 'paused');
      } else if (ev == 'low_confidence') {
        voice.say(voice.lowConf(), key: 'lowconf', minGap: const Duration(seconds: 8));
      } else if (ev == 'resumed_visibility') {
        cue = null;
      }
    }
    setState(() {});
  }

  void _startTestTimer() {
    testTimer = Timer.periodic(const Duration(seconds: 1), (tm) {
      setState(() => elapsed++);
      if (elapsed >= widget.durationS!) {
        tm.cancel();
        voice.say(voice.lang == 'ar' ? 'انتهى الوقت' : 'Time', key: 'time', minGap: Duration.zero);
        _completeSet();
      }
    });
  }

  Future<void> _resumeAfterCorrection() async {
    final s = AppScope.read(context);
    final last = counter!.faultEventLog.isEmpty ? null : counter!.faultEventLog.last.split('@').first;
    await s.db.addRecord(s.uid, 'correction', {
      'exercise_id': widget.exerciseId ?? widget.ruleId,
      'fault': last,
      'action': 'user_corrected_and_resumed',
      'set': set,
    });
    counter!.resume();
    setState(() {
      cue = t(context, 'عُد إلى وضع البداية — سيُستأنف العد بعد التحقق من الوضعية.',
          'Return to the start position — counting resumes after the position is verified.');
      cueMajor = false;
    });
  }

  Future<void> _completeSet() async {
    final c = counter;
    if (c == null) return;
    final sum = c.summary()..['set'] = set;
    setSummaries.add(sum);
    final s = AppScope.read(context);
    final exId = widget.exerciseId ?? widget.ruleId;
    if (!widget.testMode && widget.saveAsWorkout) {
      await s.db.addRecord(
          s.uid,
          'workout_set',
          {
            'exercise_id': exId,
            'reps': c.rule.type == 'hold' ? 0 : c.reps,
            'hold_s': c.holdSeconds,
            'load': 0,
            'reps_max': widget.targetReps ?? c.reps,
            'quality': sum['avg_quality'],
            'faults': c.faultTotals,
          },
          source: 'camera');
    }
    for (final e in c.faultTotals.entries) {
      for (var i = 0; i < e.value; i++) {
        await s.db.addRecord(s.uid, 'fault', {'exercise_id': exId, 'code': e.key}, source: 'camera');
      }
    }
    voice.say(voice.setDone(set), key: 'setdone', minGap: Duration.zero);
    if (set >= widget.sets || widget.testMode) {
      _finish();
      return;
    }
    setState(() {
      restLeft = widget.restS;
      cue = null;
    });
    voice.say(voice.rest(widget.restS), key: 'rest', minGap: Duration.zero);
    restTimer = Timer.periodic(const Duration(seconds: 1), (tm) {
      if (restLeft == null) {
        tm.cancel();
        return;
      }
      if (restLeft! <= 1) {
        tm.cancel();
        setState(() {
          restLeft = null;
          set++;
          counter = RepCounter(c.rule);
          fr = null;
        });
        voice.say(voice.lang == 'ar' ? 'المجموعة $set' : 'Set $set', key: 'set', minGap: Duration.zero);
      } else {
        setState(() => restLeft = restLeft! - 1);
        if (restLeft == 10) voice.say(voice.breath(), key: 'breath');
      }
    });
  }

  Future<void> _finish() async {
    if (finished) return;
    finished = true;
    testTimer?.cancel();
    restTimer?.cancel();
    final s = AppScope.read(context);
    Map<String, dynamic> result;
    if (romMode) {
      result = {
        'mode': 'rom',
        'joints': romJoints,
        'left_max': romLeftMax, 'left_min': romLeftMin,
        'right_max': romRightMax, 'right_min': romRightMin,
      };
    } else {
      final reps = setSummaries.fold<int>(0, (a, x) => a + (x['reps'] as int));
      final hold = setSummaries.fold<double>(0, (a, x) => a + (x['hold_s'] as num).toDouble());
      result = {
        'mode': counter?.rule.type ?? 'reps',
        'exercise_id': widget.exerciseId ?? widget.ruleId,
        'sets': setSummaries,
        'total_reps': reps,
        'total_hold_s': hold,
      };
      if (!widget.testMode && widget.saveAsWorkout && setSummaries.isNotEmpty) {
        await s.db.addRecord(s.uid, 'camera_session', result, source: 'camera');
      }
    }
    await sub?.cancel();
    await svc.stop();
    if (mounted) Navigator.pop(context, result);
  }

  @override
  void dispose() {
    sub?.cancel();
    restTimer?.cancel();
    testTimer?.cancel();
    svc.dispose();
    voice.stopSpeaking();
    super.dispose();
  }

  Future<void> _voiceCommand() async {
    if (!await voice.initStt()) {
      toast(context, t(context, 'التعرف على الصوت غير متاح على هذا الجهاز', 'Speech recognition not available on this device'));
      return;
    }
    await voice.listen((w) {
      final cmd = parseCommand(w);
      if (cmd == VoiceCommand.resume && fr?.state == CoachState.pausedFault) _resumeAfterCorrection();
      if (cmd == VoiceCommand.stop) _finish();
      if (cmd == VoiceCommand.next) _completeSet();
      if (cmd == VoiceCommand.note) {
        final s = AppScope.read(context);
        s.db.addRecord(s.uid, 'voice_note', {'text': w, 'exercise_id': widget.exerciseId});
        toast(context, t(context, 'تم حفظ الملاحظة', 'Note saved'));
      }
    }, offline: true);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final ctl = svc.controller;
    final title = widget.exerciseId != null ? s.exName(context, widget.exerciseId!) : widget.ruleId;
    final state = fr?.state;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: Text(title), actions: [
        IconButton(onPressed: _flip, icon: const Icon(Icons.cameraswitch), tooltip: t(context, 'تبديل الكاميرا', 'Switch camera')),
        if (s.modules['voice'] == true)
          IconButton(onPressed: _voiceCommand, icon: const Icon(Icons.mic), tooltip: t(context, 'أمر صوتي', 'Voice command')),
        IconButton(
            icon: const Icon(Icons.personal_injury, color: AmeColors.amber),
            tooltip: t(context, 'تسجيل ألم', 'Log pain'),
            onPressed: () async {
              final d = await logPain(context, exerciseId: widget.exerciseId);
              if (d != null && !d.allowsTraining) _finish();
            }),
        IconButton(icon: const Icon(Icons.emergency, color: AmeColors.red), onPressed: () => showSymptomCheck(context)),
      ]),
      body: error != null
          ? Center(
              child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                  error == 'camera_denied'
                      ? t(context, 'تم رفض إذن الكاميرا. فعّله من إعدادات الهاتف.', 'Camera permission denied. Enable it in phone settings.')
                      : '${t(context, 'تعذر تشغيل الكاميرا', 'Camera could not start')}: $error',
                  style: const TextStyle(color: Colors.white),
                  textAlign: TextAlign.center),
            ))
          : (ctl == null || !ctl.value.isInitialized)
              ? const Center(child: CircularProgressIndicator())
              : Stack(fit: StackFit.expand, children: [
                  FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: ctl.value.previewSize?.height ?? 480,
                      height: ctl.value.previewSize?.width ?? 640,
                      child: CameraPreview(ctl),
                    ),
                  ),
                  if (frame != null)
                    CustomPaint(
                      painter: SkeletonPainter(frame!.pose, frame!.imageSize,
                          mirror: svc.isFront, faultHighlight: state == CoachState.pausedFault),
                    ),
                  Positioned(top: 8, left: 8, right: 8, child: _hud(context)),
                  if (cue != null)
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 110,
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: (cueMajor ? AmeColors.red : AmeColors.amber).withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(14)),
                        child: Text(cue!, style: const TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  if (state == CoachState.pausedLowConfidence)
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        color: Colors.black54,
                        child: Text(
                            t(context, 'الجسم غير واضح أو ثقة النموذج منخفضة. توقف التحليل — ابتعد قليلاً وحسّن الإضاءة.',
                                'Body not clearly visible / low model confidence. Analysis paused — step back and improve lighting.'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 16)),
                      ),
                    ),
                  if (restLeft != null)
                    Container(
                      color: Colors.black87,
                      child: Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(t(context, 'راحة', 'Rest'), style: const TextStyle(color: Colors.white70, fontSize: 22)),
                          Text('$restLeft', style: const TextStyle(color: AmeColors.green, fontSize: 72, fontWeight: FontWeight.bold)),
                          Text(t(context, 'تنفس بعمق: شهيق من الأنف وزفير ببطء', 'Breathe: in through the nose, out slowly'),
                              style: const TextStyle(color: Colors.white70)),
                          TextButton(onPressed: () => setState(() => restLeft = 1), child: Text(t(context, 'تخطي', 'Skip'))),
                        ]),
                      ),
                    ),
                  Positioned(left: 12, right: 12, bottom: 20, child: _controls(context, state)),
                ]),
    );
  }

  Widget _hud(BuildContext context) {
    final c = counter;
    final items = <Widget>[];
    if (romMode) {
      items.addAll([
        _chip(t(context, 'الزاوية', 'Angle'), fmt(romLive)),
        _chip(t(context, 'يسار أقصى/أدنى', 'L max/min'), '${fmt(romLeftMax)}/${fmt(romLeftMin)}'),
        _chip(t(context, 'يمين أقصى/أدنى', 'R max/min'), '${fmt(romRightMax)}/${fmt(romRightMin)}'),
      ]);
    } else if (c != null) {
      final isHold = c.rule.type == 'hold';
      items.addAll([
        _chip(isHold ? t(context, 'الثبات', 'Hold') : t(context, 'التكرارات', 'Reps'),
            isHold ? '${c.holdSeconds.toStringAsFixed(1)} s' : '${c.reps}${widget.targetReps != null && widget.durationS == null ? '/${widget.targetReps}' : ''}'),
        if (!widget.testMode) _chip(t(context, 'المجموعة', 'Set'), '$set/${widget.sets}'),
        _chip(t(context, 'الزاوية', 'Angle'), fmt(fr?.angle)),
        if (widget.durationS != null) _chip(t(context, 'الوقت', 'Time'), '${widget.durationS! - elapsed}s'),
        if (c.partials > 0) _chip(t(context, 'غير مكتمل', 'Partial'), '${c.partials}'),
        _chip(t(context, 'الحالة', 'State'), _stateLabel(context, fr?.state)),
      ]);
      if (c.repLog.isNotEmpty) {
        final r = c.repLog.last;
        items.add(_chip(t(context, 'المدى/السرعة', 'ROM/speed'), '${r.romDeg.round()}° • ${r.velocityDegS.round()}°/s'));
        items.add(_chip(t(context, 'الجودة', 'Quality'), '${r.quality}%'));
      }
    }
    return Wrap(spacing: 6, runSpacing: 6, children: items);
  }

  String _stateLabel(BuildContext c, CoachState? st) {
    switch (st) {
      case CoachState.active:
        return t(c, 'نشط', 'Active');
      case CoachState.pausedFault:
        return t(c, 'متوقف للتصحيح', 'Paused for correction');
      case CoachState.pausedLowConfidence:
        return t(c, 'غير واضح', 'Not visible');
      default:
        return t(c, 'اتخذ وضع البداية', 'Get into start position');
    }
  }

  Widget _chip(String a, String b) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(12)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(a, style: const TextStyle(color: Colors.white60, fontSize: 11)),
          Text(b, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        ]),
      );

  Widget _controls(BuildContext context, CoachState? state) => Row(children: [
        if (state == CoachState.pausedFault)
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AmeColors.green, padding: const EdgeInsets.all(14)),
              onPressed: _resumeAfterCorrection,
              icon: const Icon(Icons.play_arrow),
              label: Text(t(context, 'استكمال بعد التصحيح', 'Continue after correcting')),
            ),
          ),
        if (state != CoachState.pausedFault && !romMode && widget.durationS == null)
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)),
              onPressed: _completeSet,
              child: Text(t(context, 'إنهاء المجموعة', 'End set')),
            ),
          ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AmeColors.navy2),
            onPressed: () {
              if (!romMode && counter != null && (counter!.reps > 0 || counter!.holdSeconds > 0) &&
                  setSummaries.length < set) {
                _completeSet().then((_) => _finish());
              } else {
                _finish();
              }
            },
            child: Text(t(context, 'إنهاء', 'Finish')),
          ),
        ),
      ]);
}
