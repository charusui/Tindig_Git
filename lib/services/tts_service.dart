import 'package:flutter_tts/flutter_tts.dart';

class TtsService {
  final FlutterTts _flutterTts = FlutterTts();

  TtsService() {
    _initTts();
  }

  Future<void> _initTts() async {
    // 1. CRITICAL: Wait for speech to finish before code continues
    // This fixes the issue where the mic opens before the voice is done.
    await _flutterTts.awaitSpeakCompletion(true); 
    
    // 2. Set Language
    await _flutterTts.setLanguage("en-US");
    
    // 3. Audio settings for loud and clear voice
    await _flutterTts.setSpeechRate(0.5); // Slower for better understanding
    await _flutterTts.setVolume(1.0);     // Max volume
    await _flutterTts.setPitch(1.0);      // Natural pitch
    
    // 4. iOS Audio Category 
    await _flutterTts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.playback,
        [
          IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
          IosTextToSpeechAudioCategoryOptions.allowBluetooth,
          IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
        ]
    );
  }

  Future<void> speak(String text) async {
    // Stop any previous speech to prevent overlapping
    await _flutterTts.stop(); 
    if (text.isNotEmpty) {
      await _flutterTts.speak(text);
    }
  }

  Future<void> stop() async {
    await _flutterTts.stop();
  }
}