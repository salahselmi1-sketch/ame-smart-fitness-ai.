// Adapter: camera frames → Google ML Kit Pose Detection (on-device, offline)
// → engine [Pose]. No frame or image leaves the device.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart' as mk;
import '../engines/pose/pose_core.dart';

String _snake(String camel) =>
    camel.replaceAllMapped(RegExp(r'[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');

Pose toEnginePose(mk.Pose p) => {
      for (final e in p.landmarks.entries)
        _snake(e.key.name): Landmark(e.value.x, e.value.y, e.value.likelihood),
    };

class PoseFrame {
  final Pose pose;
  final Size imageSize; // upright image size
  final int tMs;
  const PoseFrame(this.pose, this.imageSize, this.tMs);
}

class PoseService {
  CameraController? controller;
  CameraDescription? camera;
  final _detector = mk.PoseDetector(
      options: mk.PoseDetectorOptions(mode: mk.PoseDetectionMode.stream, model: mk.PoseDetectionModel.base));
  final _stillDetector = mk.PoseDetector(
      options: mk.PoseDetectorOptions(mode: mk.PoseDetectionMode.single, model: mk.PoseDetectionModel.accurate));
  final _frames = StreamController<PoseFrame?>.broadcast();
  Stream<PoseFrame?> get frames => _frames.stream;
  bool _busy = false;
  final _sw = Stopwatch();
  int processedFrames = 0;
  double avgLatencyMs = 0;

  static const _orient = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  Future<void> start({bool front = true}) async {
    final cams = await availableCameras();
    if (cams.isEmpty) throw StateError('no_camera');
    camera = cams.firstWhere(
        (c) => c.lensDirection == (front ? CameraLensDirection.front : CameraLensDirection.back),
        orElse: () => cams.first);
    controller = CameraController(camera!, ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888);
    await controller!.initialize();
    _sw.start();
    await controller!.startImageStream(_onImage);
  }

  bool get isFront => camera?.lensDirection == CameraLensDirection.front;

  mk.InputImage? _toInput(CameraImage image) {
    final cam = camera!;
    final sensor = cam.sensorOrientation;
    mk.InputImageRotation? rotation;
    if (Platform.isIOS) {
      rotation = mk.InputImageRotationValue.fromRawValue(sensor);
    } else {
      var comp = _orient[controller!.value.deviceOrientation] ?? 0;
      comp = cam.lensDirection == CameraLensDirection.front
          ? (sensor + comp) % 360
          : (sensor - comp + 360) % 360;
      rotation = mk.InputImageRotationValue.fromRawValue(comp);
    }
    if (rotation == null) return null;
    final format = mk.InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null ||
        (Platform.isAndroid && format != mk.InputImageFormat.nv21) ||
        (Platform.isIOS && format != mk.InputImageFormat.bgra8888)) {
      return null;
    }
    if (image.planes.length != 1) return null;
    final plane = image.planes.first;
    return mk.InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: mk.InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  Future<void> _onImage(CameraImage image) async {
    if (_busy) return; // drop frames while busy (keeps latency low on weak phones)
    _busy = true;
    final t0 = _sw.elapsedMilliseconds;
    try {
      final input = _toInput(image);
      if (input == null) return;
      final poses = await _detector.processImage(input);
      final rot = input.metadata!.rotation;
      final upright = (rot == mk.InputImageRotation.rotation90deg || rot == mk.InputImageRotation.rotation270deg)
          ? Size(image.height.toDouble(), image.width.toDouble())
          : Size(image.width.toDouble(), image.height.toDouble());
      final t = _sw.elapsedMilliseconds;
      processedFrames++;
      avgLatencyMs = avgLatencyMs * 0.9 + (t - t0) * 0.1;
      _frames.add(poses.isEmpty ? PoseFrame(const {}, upright, t) : PoseFrame(toEnginePose(poses.first), upright, t));
    } catch (e) {
      debugPrint('pose error $e');
    } finally {
      _busy = false;
    }
  }

  /// Still photo analysis (posture). Returns pose + image size.
  Future<PoseFrame?> analyzeFile(String path) async {
    final poses = await _stillDetector.processImage(mk.InputImage.fromFilePath(path));
    final bytes = await File(path).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final fi = await codec.getNextFrame();
    final size = Size(fi.image.width.toDouble(), fi.image.height.toDouble());
    if (poses.isEmpty) return PoseFrame(const {}, size, 0);
    return PoseFrame(toEnginePose(poses.first), size, 0);
  }

  Future<void> stop() async {
    try {
      if (controller?.value.isStreamingImages == true) await controller!.stopImageStream();
    } catch (_) {}
    await controller?.dispose();
    controller = null;
  }

  Future<void> dispose() async {
    await stop();
    await _detector.close();
    await _stillDetector.close();
    await _frames.close();
  }
}
