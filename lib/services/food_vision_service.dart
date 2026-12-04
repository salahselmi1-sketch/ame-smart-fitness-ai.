// On-device image labelling and barcode reading for food logging.
// Output = suggestions only; the user confirms the food and enters grams.
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';

class FoodVisionService {
  final _labeler = ImageLabeler(options: ImageLabelerOptions(confidenceThreshold: 0.55));
  final _barcode = BarcodeScanner(formats: [BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upca, BarcodeFormat.upce]);

  Future<List<Map<String, dynamic>>> labels(String path) async {
    final ls = await _labeler.processImage(InputImage.fromFilePath(path));
    return ls.map((l) => {'label': l.label, 'confidence': l.confidence}).toList();
  }

  Future<String?> barcode(String path) async {
    final b = await _barcode.processImage(InputImage.fromFilePath(path));
    return b.isEmpty ? null : b.first.rawValue;
  }

  Future<void> dispose() async {
    await _labeler.close();
    await _barcode.close();
  }
}
