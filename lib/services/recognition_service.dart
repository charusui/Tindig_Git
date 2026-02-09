import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:image/image.dart' as img;

class RecognitionService {
  Interpreter? _interpreter;
  
  static const int inputSize = 224; 

  // THRESHOLDS
  static const double productThreshold = 22.0; 
  static const double faceThreshold = 22; 

  Future<void> initialize() async {
    try {
      _interpreter = await Interpreter.fromAsset('assets/model.tflite');
    } catch (e) {
      debugPrint('AI Error: $e');
    }
  }

  Future<List<double>> _imageToVector(File imageFile) async {
    if (_interpreter == null) throw Exception("Model not loaded");

    final imageBytes = await imageFile.readAsBytes();
    img.Image? originalImage = img.decodeImage(imageBytes);
    if (originalImage == null) throw Exception("Could not decode image");

    final resizedImage = img.copyResize(originalImage, width: inputSize, height: inputSize);

    var input = List.generate(1, (i) => List.generate(inputSize, (y) => List.generate(inputSize, (x) {
      var pixel = resizedImage.getPixel(x, y);
      return [pixel.r / 255.0, pixel.g / 255.0, pixel.b / 255.0];
    })));

    var outputShape = _interpreter!.getOutputTensor(0).shape; 
    var output = List.filled(outputShape.reduce((a, b) => a * b), 0.0).reshape(outputShape);

    _interpreter!.run(input, output);
    return List<double>.from(output[0]);
  }

  // IDENTIFY ITEM
  Future<Map<String, dynamic>?> identifyItem(File imageFile, {String boxName = 'product_fingerprints'}) async {
    List<double> currentVector = await _imageToVector(imageFile);
    final box = Hive.box(boxName); 

    double currentThreshold = (boxName == 'face_fingerprints') 
        ? faceThreshold 
        : productThreshold;

    String? bestMatchName;
    double? bestMatchPrice;
    double minDistance = 9999.0;

    for (var key in box.keys) {
      var savedItem = box.get(key) as Map;
      List<double> savedVector = List<double>.from(savedItem['vector']);
      double dist = _euclideanDistance(currentVector, savedVector);
      
      if (dist < minDistance) {
        minDistance = dist;
      }
    }

    if (minDistance < currentThreshold) {
       for (var key in box.keys) {
          var savedItem = box.get(key) as Map;
          List<double> savedVector = List<double>.from(savedItem['vector']);
          double dist = _euclideanDistance(currentVector, savedVector);
          
          if (dist == minDistance) {
             bestMatchName = savedItem['name'];
             bestMatchPrice = savedItem['price'];
             break;
          }
       }
    }

    if (bestMatchName != null) {
      return {
        'match': true,
        'name': bestMatchName, 
        'price': bestMatchPrice,
        'distance': minDistance
      };
    }
    
    return {
      'match': false,
      'name': 'Unknown',
      'unknown_vector': currentVector,
      'debug_distance': minDistance 
    }; 
  }

  Future<void> enrollItem({
    required File imageFile, 
    required String name, 
    required double price, 
    required String boxName
  }) async {
    List<double> vector = await _imageToVector(imageFile);
    final box = Hive.box(boxName);
    await box.add({
      'name': name, 
      'price': price, 
      'vector': vector
    });
  }

  // This ensures that if "Alice" was registered 3 times, ALL 3 are removed.
  Future<void> removeItem(String name, {String boxName = 'face_fingerprints'}) async {
    final box = Hive.box(boxName);
    
    // 1. Find ALL keys that match the name
    final keysToDelete = box.keys.where((key) {
      final item = box.get(key) as Map;
      return item['name'].toString().trim() == name.trim();
    }).toList();

    // 2. Delete them all
    if (keysToDelete.isNotEmpty) {
      await box.deleteAll(keysToDelete);
      debugPrint("Removed ${keysToDelete.length} entries for: $name");
    } else {
      debugPrint("No items found to remove for: $name");
    }
  }

  double _euclideanDistance(List<double> v1, List<double> v2) {
    double sum = 0;
    for (int i = 0; i < v1.length; i++) {
      sum += pow((v1[i] - v2[i]), 2);
    }
    return sqrt(sum);
  }
}