import 'dart:convert';
import 'dart:io';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:flutter/material.dart';

class GeminiService {
  // Singleton Pattern
  static final GeminiService _instance = GeminiService._internal();
  factory GeminiService() => _instance;
  GeminiService._internal() {
    _model = GenerativeModel(
      model: _modelId,
      apiKey: _apiKey,
      generationConfig: GenerationConfig(
        responseMimeType: 'application/json', 
        temperature: 0.2, // Lowered for factual accuracy
      ),
    );
  }

  // CONFIGURATION
  final String _modelId = 'gemini-3-flash-preview'; 
  final String _apiKey = dotenv.get('GEMINI_API_KEY', fallback: '');
  late final GenerativeModel _model;

  // Analyzes a video clip of a bill to check for holographic movement.
  Future<Map<String, dynamic>> validateBillVideo(File videoFile) async {
    try {
      debugPrint("Gemini: Analyzing Bill Video...");

      // 1. Prepare Video Data (Crucial: Use video/mp4)
      final bytes = await videoFile.readAsBytes();
      final videoPart = DataPart('video/mp4', bytes);

      // 2. Strict Prompt for Holograms & Value
      final prompt = TextPart("""
        Analyze this video of a banknote to verify its denomination and authenticity. 
        While the current focus is on the Philippine Peso, you are capable of identifying 
        global currencies (e.g., USD, EUR) by their unique security features.

        1. IDENTIFY: What is the currency and its denomination? (e.g., 1000 PHP, 100 USD).
        2. ANALYZE SECURITY FEATURES:
          - Focus on the security thread/ribbon. Does it shimmer, shift color, or show 3D movement as the bill tilts?
          - Look for Intaglio (raised ink) textures and highlights on the main portrait.
          - Verify watermarks or optically variable devices (OVDs) visible in the lighting.

        Return ONLY a JSON object:
        {
          "currency": "PHP",
          "value": 1000, 
          "isLegit": true, 
          "reason": "Security thread shifted color and Intaglio texture detected on portrait."
        }

        Rules:
        - If the bill is blurry or not visible, return "value": 0, "isLegit": false.
        - If security features look flat, static, or printed on, return "isLegit": false.
        - Be strict: high-quality counterfeits often fail the motion/shimmer test.
      """);

      // 3. Send to Gemini 
      final response = await _model.generateContent([
        Content.multi([prompt, videoPart])
      ]);

      debugPrint("Response: ${response.text}");

      if (response.text != null) {
        return _parseCleanJson(response.text!);
      }
      
      return {"value": 0, "isLegit": false, "reason": "No response from AI"};

    } catch (e) {
      debugPrint("Gemini Video Error : $e");
      return {"value": 0, "isLegit": false, "reason": "Connection failed"};
    }
  }

  // Helper to clean JSON
  Map<String, dynamic> _parseCleanJson(String rawText) {
    try {
      final clean = rawText.replaceAll('```json', '').replaceAll('```', '').trim();
      return jsonDecode(clean);
    } catch (e) {
      return {"value": 0, "isLegit": false, "reason": "AI Error"};
    }
  }
  
  // Returns TRUE if Gemini thinks this snapshot shows theft/concealment.
  Future<bool> verifyTheftSuspicion(File imageFile) async {
    try {
      final imageBytes = await imageFile.readAsBytes();

      final prompt = TextPart('''
        Analyze this security camera frame from a store.
        A local algorithm flagged this as "Suspicious Concealment".
        
        Answer in JSON: { "is_theft": boolean, "confidence": number, "reason": string }
        
        Criteria for is_theft=true:
        1. Person is putting an item into a pocket, bag, or under clothing.
        2. Person is gripping an item in a way to conceal it (palming).
        
        Criteria for is_theft=false:
        1. Person is reading a label or inspecting the item.
        2. Person is holding the item openly/casually.
        3. Image is blurry or unclear.
      ''');

      final imagePart = DataPart('image/jpeg', imageBytes);

      final response = await _model.generateContent([
        Content.multi([prompt, imagePart])
      ]);

      debugPrint("Gemini Security Verdict: ${response.text}");

      if (response.text != null) {
        final cleanJson = response.text!.replaceAll('```json', '').replaceAll('```', '').trim();
        final Map<String, dynamic> data = jsonDecode(cleanJson);
        return data['is_theft'] == true;
      }
      return false;

    } catch (e) {
      debugPrint("Gemini Security Error: $e");
      return false; 
    }
  }

  Future<List<dynamic>> analyzeShelfVideo(File videoFile) async {
    try {
      debugPrint("Reading 60s video file...");
      final videoBytes = await videoFile.readAsBytes();

      // Updated Prompt for Long Panning Videos
      final prompt = TextPart("""
        You are an AI Inventory Auditor. Analyze this 60-second continuous video of a store shelf.
        The camera is panning across the aisle.
        
        TASK:
        1. Identify distinct products as they appear in the video stream.
        2. Count the visible stock for each product.
        3. CRITICAL: Since the camera is panning, do NOT double-count the same item if it stays in frame for multiple seconds. Track the unique items spatially.
        4. Identify items that are LOW on stock (less than 5 units or visible gaps).

        Return a JSON List of the items found:
        [
          {
            "name": "Brand/Product Name", 
            "estimated_count": 5, 
            "reason": "Counted 5 distinct units during pan"
          }
        ]
      """);

      final videoPart = DataPart('video/mp4', videoBytes);

      debugPrint("Sending video to Gemini (This may take a moment due to file size)...");
      final response = await _model.generateContent([
        Content.multi([prompt, videoPart])
      ]);
      
      final cleanJson = response.text?.replaceAll('```json', '').replaceAll('```', '').trim();
      
      if (cleanJson != null) {
          try {
            final List<dynamic> items = jsonDecode(cleanJson);
            debugPrint("Gemini Found: ${items.length} items");
            return items;
          } catch (e) {
            debugPrint("JSON Parse Error: $e");
            return [];
          }
      }
    } catch (e) {
      debugPrint("Gemini Video Error: $e");
    }
    return [];
  }
}