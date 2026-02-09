import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;

class PrivacyService {
  // Configure specifically for speed
  static final _faceDetector = FaceDetector(
    options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.fast, 
      enableLandmarks: false,
      enableContours: false,
    ),
  );

  // Detects faces and pixelates them in place. Returns the modified file.
  static Future<File> blurFaces(File imageFile) async {
    try {
      // 1. Detect Faces (Local ML)
      final inputImage = InputImage.fromFile(imageFile);
      final List<Face> faces = await _faceDetector.processImage(inputImage);

      // No faces? Don't waste time decoding/encoding.
      if (faces.isEmpty) return imageFile; 

      // 2. Decode Image for Editing
      final bytes = await imageFile.readAsBytes();
      img.Image? originalImage = img.decodeImage(bytes);
      if (originalImage == null) return imageFile;

      // 3. Pixelate Each Face
      for (Face face in faces) {
        final rect = face.boundingBox;
        
        // Safety Clamps (Prevent crashing if box is outside image)
        int x = rect.left.toInt().clamp(0, originalImage.width - 1);
        int y = rect.top.toInt().clamp(0, originalImage.height - 1);
        int w = rect.width.toInt().clamp(1, originalImage.width - x);
        int h = rect.height.toInt().clamp(1, originalImage.height - y);

        // Crop -> Shrink -> Grow -> Paste
        // This removes detail without heavy math calculations
        img.Image faceCrop = img.copyCrop(originalImage, x: x, y: y, width: w, height: h);
        
        // Shrink to tiny size (e.g. 15px wide)
        img.Image tinyFace = img.copyResize(faceCrop, width: w ~/ 15, height: h ~/ 15);
        
        // Scale back up using "Nearest Neighbor" (creates the blocky pixel effect)
        img.Image pixelatedFace = img.copyResize(tinyFace, width: w, height: h, interpolation: img.Interpolation.nearest);

        img.compositeImage(originalImage, pixelatedFace, dstX: x, dstY: y);
      }

      // 4. Save Changes
      await imageFile.writeAsBytes(img.encodeJpg(originalImage));
      return imageFile;

    } catch (e) {
      debugPrint("Privacy Blur Error: $e");
      return imageFile; // Fail safe: return original if blur fails
    }
  }
}