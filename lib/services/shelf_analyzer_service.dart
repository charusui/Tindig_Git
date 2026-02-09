import 'dart:io';
import 'dart:ui'; 
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'recognition_service.dart'; 

class ShelfAnalyzerService {
  late ObjectDetector _objectDetector;
  final RecognitionService _ai = RecognitionService();

  Future<void> initialize() async {
    await _ai.initialize();

    final options = ObjectDetectorOptions(
      mode: DetectionMode.single, 
      classifyObjects: true,
      multipleObjects: true, 
    );
    _objectDetector = ObjectDetector(options: options);
    debugPrint("ShelfAnalyzer: Initialized");
  }

  void dispose() {
    _objectDetector.close();
  }

  // MAIN FUNCTION
  Future<Map<String, int>> analyzeShelfPhoto(File rawPhotoFile) async {
    final Map<String, int> counts = {};

    try {
      // STEP 1: PHYSICALLY ROTATE IMAGE PIXELS
      // Must do this first so ML Kit and our Cropper agree on coordinates (0,0)
      final File fixedFile = await _fixRotationAndSave(rawPhotoFile);
      
      // STEP 2: Load the Upright Image into Memory for Cropping later
      final bytes = await fixedFile.readAsBytes();
      final img.Image? uprightImage = img.decodeImage(bytes);
      if (uprightImage == null) return {};

      // STEP 3: Run ML Kit on the UPRIGHT file
      final inputImage = InputImage.fromFile(fixedFile);
      final objects = await _objectDetector.processImage(inputImage);

      if (objects.isEmpty) {
        debugPrint("No objects detected.");
        return {};
      }

      debugPrint("Found ${objects.length} objects. Processing...");

      for (var detectedObject in objects) {
        // Crop using the aligned coordinates
        final File? cropFile = await _cropSquareObject(uprightImage, detectedObject.boundingBox);
        
        if (cropFile != null) {
          final result = await _ai.identifyItem(cropFile, boxName: 'product_fingerprints');

          if (result != null && result['match'] == true) {
            String name = result['name'];
            counts[name] = (counts[name] ?? 0) + 1;
            debugPrint("Matched: $name (Dist: ${result['distance'].toStringAsFixed(3)})");
          } else {
            // Debugging help
            double dist = result?['debug_distance'] ?? 9.9;
            debugPrint("Unknown Item (Best match dist: ${dist.toStringAsFixed(3)})");
          }
        }
      }

    } catch (e) {
      debugPrint("Shelf Analysis Error: $e");
    }

    return counts;
  }

  // Bake Orientation & Save to Temp
  Future<File> _fixRotationAndSave(File rawFile) async {
    final bytes = await rawFile.readAsBytes();
    img.Image? image = img.decodeImage(bytes);
    if (image == null) return rawFile;

    // This applies the Exif rotation to the actual pixels
    image = img.bakeOrientation(image);

    final tempDir = await getTemporaryDirectory();
    final fileName = 'upright_${DateTime.now().microsecondsSinceEpoch}.jpg';
    final fixedFile = File('${tempDir.path}/$fileName');
    
    // Save as JPG so ML Kit can read it
    await fixedFile.writeAsBytes(img.encodeJpg(image));
    
    return fixedFile;
  }

  // EXPAND RECT TO SQUARE
  Future<File?> _cropSquareObject(img.Image original, Rect boundingBox) async {
    try {
      // 1. Get center of detection
      double centerX = boundingBox.center.dx;
      double centerY = boundingBox.center.dy;

      // 2. Determine square size (Max dimension + 20% padding)
      double size = max(boundingBox.width, boundingBox.height) * 1.2;

      // 3. Calculate crop coordinates
      int w = size.toInt();
      int h = size.toInt();
      int x = (centerX - (w / 2)).toInt();
      int y = (centerY - (h / 2)).toInt();

      // 4. Clamp to image boundaries
      if (x < 0) x = 0;
      if (y < 0) y = 0;
      if (x + w > original.width) w = original.width - x;
      if (y + h > original.height) h = original.height - y;

      // 5. Ensure valid square (prevent crashes on edge cases)
      int finalSize = min(w, h);
      if (finalSize <= 0) return null;

      // Crop
      final img.Image cropped = img.copyCrop(original, x: x, y: y, width: finalSize, height: finalSize);

      // Save Crop
      final tempDir = await getTemporaryDirectory();
      final fileName = 'shelf_crop_${DateTime.now().microsecondsSinceEpoch}.jpg';
      final file = File('${tempDir.path}/$fileName');
      await file.writeAsBytes(img.encodeJpg(cropped));

      return file;
    } catch (e) {
      debugPrint("Crop Error: $e");
      return null;
    }
  }
}