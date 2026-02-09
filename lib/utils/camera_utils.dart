import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';

class CameraUtils {
  static final _orientations = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  /// Converts a [CameraImage] to an [InputImage] for ML Kit processing.
  static InputImage? convertCameraImage(CameraImage image, CameraDescription camera) {
    final sensorOrientation = camera.sensorOrientation;
    var rotation = 0;
    
    // Calculate proper rotation based on platform
    if (Platform.isAndroid) {
      var rotationCompensation = _orientations[ServicesBinding.instance.defaultBinaryMessenger.send('flutter/lifecycle', ByteData(0))]; 
      // Fallback if lifecycle binding isn't available immediately
      rotationCompensation ??= 0; 
      rotation = (sensorOrientation - rotationCompensation + 360) % 360;
    } else {
      rotation = sensorOrientation;
    }

    // Get the ML Kit Rotation enum
    final inputRotation = InputImageRotationValue.fromRawValue(rotation);
    if (inputRotation == null) return null;

    // Get the ML Kit Format enum
    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    
    // Validate format (NV21 for Android, BGRA8888 for iOS are standard defaults)
    if (format == null || 
       (Platform.isAndroid && format != InputImageFormat.nv21 && format != InputImageFormat.yv12) ||
       (Platform.isIOS && format != InputImageFormat.bgra8888)) {
       // In some rare cases, formats might differ, but these are the Safe Defaults for the plugins.
       // If format is null, we can't process it.
       if (format == null) return null;
    }

    // Concatenate all planes into a single byte buffer
    final WriteBuffer allBytes = WriteBuffer();
    for (final Plane plane in image.planes) {
      allBytes.putUint8List(plane.bytes);
    }
    final bytes = allBytes.done().buffer.asUint8List();

    // Define image size
    final size = Size(image.width.toDouble(), image.height.toDouble());

    // Create Metadata
    final inputImageMetadata = InputImageMetadata(
      size: size,
      rotation: inputRotation,
      format: format,
      bytesPerRow: image.planes[0].bytesPerRow,
    );

    return InputImage.fromBytes(
      bytes: bytes,
      metadata: inputImageMetadata,
    );
  }
}