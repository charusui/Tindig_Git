import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/gemini_service.dart';
import '../services/tts_service.dart'; // TTS Service

class MoneyValidatorScreen extends StatefulWidget {
  const MoneyValidatorScreen({super.key});

  @override
  State<MoneyValidatorScreen> createState() => _MoneyValidatorScreenState();
}

class _MoneyValidatorScreenState extends State<MoneyValidatorScreen> {
  // Services
  final TtsService _tts = TtsService(); 
  CameraController? _controller;
  
  // State
  final List<File> _capturedBatch = []; // Stores multiple videos for batch processing
  bool _isValidating = false; 
  bool _isRecording = false; 
  bool _isFlashOn = false;
  
  // Results
  int _sessionTotal = 0;
  String _authenticityMatch = "---";
  bool? _isLastLegit;

  // Countdown
  int _recordingCountdown = 0;

  @override
  void initState() {
    super.initState();
    _initializeCamera();
    _tts.speak("Money Validator Ready. Double tap scan button to add a 5 second video to the batch.");
  }

  Future<void> _initializeCamera() async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) return;

    _controller = CameraController(
      cameras[0],
      ResolutionPreset.high,
      enableAudio: false, 
      imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
    );

    try {
      await _controller!.initialize();
      await _controller!.setFocusMode(FocusMode.auto); 
      if (!mounted) return;
      setState(() {});
    } catch (e) {
      debugPrint("Camera Error: $e");
    }
  }

  Future<void> _toggleFlash() async {
    if (_controller == null) return;
    _isFlashOn = !_isFlashOn;
    await _controller!.setFlashMode(_isFlashOn ? FlashMode.torch : FlashMode.off);
    setState(() {});
    _tts.speak(_isFlashOn ? "Flash On" : "Flash Off");
  }

  // RECORD & STORE (Batch Mode)
  Future<void> _recordHoloClip() async {
    if (_controller == null || !_controller!.value.isInitialized || _isRecording || _isValidating) return;
    
    try {
      HapticFeedback.heavyImpact();
      
      // 1. Prepare
      await _controller!.setFocusMode(FocusMode.auto); 
      await Future.delayed(const Duration(milliseconds: 500)); 
      await _controller!.startVideoRecording();
      
      setState(() { 
        _isRecording = true; 
        _recordingCountdown = 5; // Set to 5 seconds
      });
      
      await _tts.speak("Recording. Tilt bill.");

      // 2. Countdown Loop (5 Seconds)
      for (int i = 5; i > 0; i--) {
        if (!mounted) break;
        setState(() => _recordingCountdown = i);
        
        // Removed condition so it speaks 5, 4, 3, 2, 1
        _tts.speak("$i"); 
        
        await Future.delayed(const Duration(seconds: 1));
      }

      // Force UI to 0 immediately so it doesn't hang on "1" while saving
      if (mounted) {
        setState(() => _recordingCountdown = 0); 
      }

      // Stop & Store
      final XFile video = await _controller!.stopVideoRecording();
      
      if (mounted) {
        setState(() {
          _isRecording = false;
          _capturedBatch.add(File(video.path)); //  Add video to batch
        });
        
        HapticFeedback.mediumImpact();
        String msg = "Video added. Batch has ${_capturedBatch.length} items.";
        _tts.speak(msg);
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg), 
            duration: const Duration(milliseconds: 800),
            backgroundColor: Colors.blueAccent,
          )
        );
      }

    } catch (e) {
      debugPrint("Record Error: $e");
      setState(() => _isRecording = false);
      _tts.speak("Camera error. Please try again.");
    }
  }

  // PROCESS BATCH (Loop through videos)
  Future<void> _processBatch() async {
    if (_capturedBatch.isEmpty || _isValidating) return;
    
    setState(() {
      _isValidating = true;
      _authenticityMatch = "Starting Batch Analysis...";
    });

    int batchTotal = 0;
    int fakeCount = 0;
    int processed = 0;
    int totalItems = _capturedBatch.length;

    try {
      await _tts.speak("Starting analysis of $totalItems videos.");

      // Loop through stored videos one by one
      for (File video in _capturedBatch) {
        processed++;
        
        //  UPDATE UI & TTS PROGRESS
        if (mounted) {
           setState(() => _authenticityMatch = "Analyzing video $processed of $totalItems...");
           //  Speak the progress
           _tts.speak("Analyzing video $processed of $totalItems");
        }
        
        // Call video validator
        final result = await GeminiService().validateBillVideo(video);
        
        int val = 0;
        // Robust value parsing
        if (result['value'] is int) val = result['value'];
        else if (result['value'] is String) val = int.tryParse(result['value']) ?? 0;

        bool isLegit = result['isLegit'] ?? false;

        if (isLegit) {
          batchTotal += val;
        } else {
          fakeCount++;
        }
      }

      //  Update Totals
      if (mounted) {
        setState(() {
          _sessionTotal += batchTotal;
          _isLastLegit = fakeCount == 0;
          _authenticityMatch = fakeCount == 0 
              ? "Batch Validated" 
              : "$fakeCount Suspicious Bill(s)";
          _capturedBatch.clear(); // Clear batch
        });
        
        String report = "Batch complete. Added $batchTotal pesos. Session total is $_sessionTotal pesos.";
        if (fakeCount > 0) report += " Warning: $fakeCount bills were suspicious.";
        _tts.speak(report);
      }

    } catch (e) {
      debugPrint("Batch Error: $e");
      if (mounted) {
        _tts.speak("Batch analysis failed. Please check internet.");
        setState(() => _authenticityMatch = "Error");
      }
    } finally {
      if (mounted) setState(() => _isValidating = false);
    }
  }

  void _resetSession() {
    HapticFeedback.mediumImpact();
    setState(() {
      _sessionTotal = 0;
      _authenticityMatch = "---";
      _isLastLegit = null;
      _capturedBatch.clear();
    });
    _tts.speak("Session cleared.");
  }

  @override
  Widget build(BuildContext context) {
    if (_controller == null || !_controller!.value.isInitialized) {
      return const Scaffold(backgroundColor: Colors.black, body: Center(child: CircularProgressIndicator(color: Color(0xFF4C78FF))));
    }

    const String pesoSign = "\u20B1";

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Camera Feed
          Positioned.fill(child: CameraPreview(_controller!)),

          // RECORDING OVERLAY
          if (_isRecording)
            Center(
              child: Container(
                width: 200, height: 200,
                decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.5),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 5)
                ),
                child: Center(
                  child: _recordingCountdown > 0 
                    ? Text(
                        "$_recordingCountdown",
                        style: const TextStyle(color: Colors.white, fontSize: 80, fontWeight: FontWeight.bold),
                      )
                    : const CircularProgressIndicator(color: Colors.white), // Show Spinner if stuck at 0 processing
                ),
              ),
            ),

          //  Instruction Text
          if (_isRecording)
            const Positioned(
              top: 150, left: 0, right: 0,
              child: Center(
                child: Text(
                  "TILT BILL SLOWLY",
                  style: TextStyle(
                    color: Colors.white, 
                    fontSize: 24, 
                    fontWeight: FontWeight.w900,
                    shadows: [Shadow(blurRadius: 10, color: Colors.black)]
                  ),
                ),
              ),
            ),

          // Top Navigation
          if (!_isRecording)
            Positioned(
              top: 50, left: 20, right: 20,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _buildCircularButton(Icons.arrow_back, () => Navigator.pop(context), label: "Go back"),
                  _buildCircularButton(
                    _isFlashOn ? Icons.flash_on : Icons.flash_off,
                    _toggleFlash,
                    isActive: _isFlashOn,
                    label: "Toggle Flash",
                  ),
                  _buildCircularButton(Icons.refresh, _resetSession, label: "Reset session"),
                ],
              ),
            ),

          // Central Scanning Frame (Only show when NOT recording)
          if (!_isRecording)
            Center(
              child: Container(
                width: 250, height: 150,
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFF90EE90), width: 2),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),

          // Status Badges
          if (!_isRecording)
            Positioned(
              top: 150, left: 0, right: 0,
              child: Semantics(
                liveRegion: true,
                child: Column(
                  children: [
                    if (_isLastLegit != null)
                      _buildGlassBadge(
                        label: _isLastLegit! ? "VALIDATED" : "WARNING",
                        color: _isLastLegit! ? const Color(0xFF90EE90) : Colors.redAccent,
                      ),
                    const SizedBox(height: 12),
                    _buildGlassCard(
                      child: Text(
                        _authenticityMatch,
                        style: const TextStyle(
                          color: Colors.white, 
                          fontSize: 18, 
                          fontWeight: FontWeight.w800,
                          fontFamilyFallback: ['Roboto', 'Arial', 'sans-serif'],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Bottom Action Drawer
          Positioned(
            bottom: 0, left: 0, right: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 30),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.25),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(40)),
                border: Border.all(color: Colors.white.withOpacity(0.05)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!_isRecording) ...[
                    // BATCH COUNT INDICATOR
                    if (_capturedBatch.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(bottom: 15),
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                        decoration: BoxDecoration(color: Colors.orange, borderRadius: BorderRadius.circular(20)),
                        child: Text("${_capturedBatch.length} Video(s) Ready", style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                      ),

                    Semantics(
                      label: "Total Amount Detected: $pesoSign$_sessionTotal",
                      child: Text(
                        "Total: $pesoSign$_sessionTotal",
                        style: const TextStyle(
                          color: Colors.white, fontSize: 40, fontWeight: FontWeight.w900,
                          shadows: [Shadow(color: Colors.black54, blurRadius: 15)],
                          fontFamilyFallback: ['Roboto', 'Arial', 'sans-serif'],
                        ),
                      ),
                    ),
                    const SizedBox(height: 30),
                  ],

                  // 1. ADD VIDEO BUTTON
                  _buildGlowButton(
                    onTap: (_isValidating || _isRecording) ? null : _recordHoloClip,
                    color: _isRecording ? Colors.redAccent : const Color(0xFFE5A035),
                    text: _isRecording ? "RECORDING..." : "ADD BILL VIDEO (5s)",
                    textColor: Colors.white,
                    isLoading: _isRecording, 
                  ),

                  const SizedBox(height: 18),

                  // 2. PROCESS BATCH BUTTON
                  if (!_isRecording)
                    _buildGlowButton(
                      onTap: (_capturedBatch.isEmpty || _isValidating) ? null : _processBatch,
                      color: const Color(0xFF4C78FF),
                      text: "COUNT BATCH (${_capturedBatch.length})",
                      textColor: Colors.white,
                      isLoading: _isValidating,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // UI HELPERS (Unchanged)
  Widget _buildGlowButton({
    required VoidCallback? onTap,
    required Color color,
    required String text,
    required Color textColor,
    bool isLoading = false,
  }) {
    bool disabled = onTap == null;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
        width: double.infinity,
        height: 75,
        decoration: BoxDecoration(
          color: disabled ? Colors.white.withOpacity(0.05) : color,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            if (!disabled)
              BoxShadow(color: color.withOpacity(0.5), blurRadius: 20, spreadRadius: 2),
          ],
        ),
        child: Center(
          child: isLoading
              ? const SizedBox(height: 24, width: 24, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3))
              : Text(
                  text,
                  style: TextStyle(
                    color: disabled ? Colors.white24 : textColor,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    fontFamilyFallback: ['Roboto', 'Arial', 'sans-serif'],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildCircularButton(IconData icon, VoidCallback onTap,
      {bool isActive = false, required String label}) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isActive ? const Color(0xFFE5A035) : Colors.black.withOpacity(0.3),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white24),
            boxShadow: [
              if (isActive)
                BoxShadow(color: const Color(0xFFE5A035).withOpacity(0.4), blurRadius: 15)
            ],
          ),
          child: Icon(icon, color: isActive ? Colors.black : Colors.white, size: 26),
        ),
      ),
    );
  }

  Widget _buildGlassBadge({required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 35, vertical: 12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.85),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white, fontWeight: FontWeight.w900, fontSize: 20,
          fontFamilyFallback: ['Roboto', 'Arial', 'sans-serif'],
        ),
      ),
    );
  }

  Widget _buildGlassCard({required Widget child}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 18),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: child,
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }
}