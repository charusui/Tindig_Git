import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; 
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart'; 
import 'package:path/path.dart' as path;
import '../services/gemini_service.dart';

class SecurityService {
  static final SecurityService _instance = SecurityService._internal();
  factory SecurityService() => _instance;
  SecurityService._internal();

  CameraController? _activeController;
  bool _isPanicActive = false;
  bool _isBusyWithAI = false; 
  bool _isSavingEvidence = false; // Disk I/O Lock

  // Prevents accidental double-triggers
  DateTime _lastTriggerTime = DateTime.fromMillisecondsSinceEpoch(0);

  // Controls the recording duration
  Completer<void>? _recordingCompleter;

  bool get isPanicActive => _isPanicActive;
  Function(bool)? onPanicStateChanged;

  // --- GLOBAL INITIALIZATION ---
  Future<void> initialize() async {
    debugPrint("SecurityService: Initializing Global Hardware...");
    await setupCamera();
  }

  // --- ROBUST SETUP ---
  Future<void> setupCamera() async {
    if (_activeController != null && _activeController!.value.isInitialized) return;

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) return;

      _activeController = CameraController(
        cameras.first,
        ResolutionPreset.high,
        enableAudio: true,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

      await _activeController!.initialize();
      if (!_isPanicActive) await _startBufferLoop();
    } catch (e) {
      debugPrint("SecurityService: Setup Error: $e");
    }
  }

  Future<void> registerController(CameraController controller) async {
    _activeController = controller;
    if (_activeController!.value.isInitialized && !_isPanicActive) {
       await _startBufferLoop();
    }
  }

  void disposeController() {
    if (_isPanicActive || _isSavingEvidence) return;
    _stopAndDiscardBuffer(); 
    _activeController?.dispose();
    _activeController = null;
  }

  // --- TRIGGER LOGIC ---
  Future<void> verifyAndTrigger({
    required CameraController controller,
    required String localReason
  }) async {
    if (_isPanicActive || _isSavingEvidence) return;

    try {
      _isBusyWithAI = true;
      final XFile snapshot = await controller.takePicture();
      final File imageFile = File(snapshot.path);
      _isBusyWithAI = false;

      if (_isPanicActive) return;

      bool isConfirmedTheft = await GeminiService().verifyTheftSuspicion(imageFile);

      if (isConfirmedTheft) {
        // LOCK STATE IMMEDIATELY
        _isPanicActive = true;
        if (onPanicStateChanged != null) onPanicStateChanged!(true);

        await _triggerPanicSequence(
          source: "Gemini Verified: $localReason", 
          snapshotPath: imageFile.path,
          includePast: true,
        );
      } else {
        if (await imageFile.exists()) await imageFile.delete(); 
      }
    } catch (e) {
      _isBusyWithAI = false;
      debugPrint("Verification failed: $e");
    }
  }

Future<void> triggerManualPanic({String? evidencePath}) async {
    // REJECT if already saving
    if (_isSavingEvidence) return;

    // STOP if already active (Toggles to stop)
    if (_isPanicActive) {
      debugPrint("Manual Trigger received while active -> Stopping Early.");
      stopPanicEarly();
      return;
    }

    if (DateTime.now().difference(_lastTriggerTime).inSeconds < 2) return;
    _lastTriggerTime = DateTime.now();

    debugPrint("MANUAL PANIC TRIGGERED!");
    
    // LOCK STATE IMMEDIATELY
    _isPanicActive = true;
    if (onPanicStateChanged != null) onPanicStateChanged!(true);

    await _triggerPanicSequence(
      source: "Manual Panic", 
      snapshotPath: evidencePath, // PASS THE CLEAR EVIDENCE HERE
      includePast: false,
    );
  }

  // Helper to cleanly stop recording loop
  void stopPanicEarly() {
    if (_recordingCompleter != null && !_recordingCompleter!.isCompleted) {
      debugPrint("User requested Early Stop via Logic.");
      _recordingCompleter!.complete(); 
    } else {
      // If no recording loop is active but flag is true, force reset
      resetSystem();
    }
  }

  Future<void> _triggerPanicSequence({
    required String source, 
    String? snapshotPath,
    required bool includePast,
  }) async {
    if (_activeController == null || !_activeController!.value.isInitialized) {
      await setupCamera();
    }

    final CameraController camera = _activeController!;
    
    int retries = 0;
    while (_isBusyWithAI && retries < 10) {
      await Future.delayed(const Duration(milliseconds: 200));
      retries++;
    }

    HapticFeedback.heavyImpact();
    XFile? pastFootage;
    XFile? futureFootage;

    // 1. STOP PASSIVE BUFFER
    try {
      if (camera.value.isRecordingVideo) {
        pastFootage = await camera.stopVideoRecording();
        if (includePast) debugPrint("Past footage captured.");
      }
    } catch (e) { debugPrint("Buffer stop note: $e"); }

    await Future.delayed(const Duration(milliseconds: 1000));

    // 2. RECORD FUTURE (Aftermath)
    debugPrint("Step 2: Starting Aftermath Recording...");
    try {
      await camera.startVideoRecording();
      DateTime startTime = DateTime.now();
      debugPrint("Recording in progress... standing by.");
      
      _recordingCompleter = Completer<void>();
      
      // Auto-stop timer
      final autoStopTimer = Timer(const Duration(minutes: 3), () {
        if (_recordingCompleter != null && !_recordingCompleter!.isCompleted) {
          _recordingCompleter!.complete();
        }
      });

      // Wait here until either timer finishes OR user calls resetSystem()
      await _recordingCompleter!.future;
      autoStopTimer.cancel(); 

      // CHECKPOINT: If we are resetting, we might skip saving
      debugPrint("Initializing persistent save. Lock engaged.");
      _isSavingEvidence = true;

      // Ensure 2.5s minimum for file integrity
      final int elapsedMs = DateTime.now().difference(startTime).inMilliseconds;
      if (elapsedMs < 2500) {
          await Future.delayed(Duration(milliseconds: 2500 - elapsedMs));
      }
      
      if (camera.value.isRecordingVideo) {
          futureFootage = await camera.stopVideoRecording();
          debugPrint("Future footage captured: ${futureFootage.path}");
          HapticFeedback.mediumImpact();
      }
    } catch (e) { debugPrint("Recording Error: $e"); }

    // 3. SAVE LOG COMPLETELY
    await _saveLogToHive(source, pastFootage, futureFootage, snapshotPath);
  }

  Future<void> _saveLogToHive(String source, XFile? past, XFile? future, String? snapshot) async {
    final String? permanentPast = await _moveToPermanentStore(past, "past");
    final String? permanentFuture = await _moveToPermanentStore(future, "future");
    final String? permanentSnapshot = await _moveToPermanentStore(snapshot != null ? XFile(snapshot) : null, "proof");

    try {
      var box = await Hive.openBox('security_logs');
      await box.add({
        'timestamp': DateTime.now().toString(),
        'alert_type': source,
        'evidence_past': permanentPast ?? '',
        'evidence_future': permanentFuture ?? '',
        'snapshot_proof': permanentSnapshot ?? '',
        'synced': false
      });
      debugPrint("INCIDENT LOG SAVED TO HIVE."); 
      
      // LIFT ALL LOCKS
      _isSavingEvidence = false;
      _isPanicActive = false;
      
      // FINAL INTERNAL RESET
      _internalReset();
    } catch (e) {
      debugPrint("HIVE SAVE ERROR: $e");
      _isSavingEvidence = false;
      _isPanicActive = false;
      _internalReset();
    }
  }

  Future<String?> _moveToPermanentStore(XFile? tempFile, String suffix) async {
    if (tempFile == null) return null;
    try {
      final Directory appDir = await getApplicationDocumentsDirectory();
      final String fileName = "TINDIG_${DateTime.now().millisecondsSinceEpoch}_$suffix.mp4";
      final String newPath = path.join(appDir.path, fileName);
      final File source = File(tempFile.path);
      if (await source.exists() && await source.length() > 0) {
        await source.copy(newPath);
        return newPath;
      }
      return null;
    } catch (e) { return null; }
  }

  // EXTERNAL RESET: NOW FORCES SHUTDOWN
  void resetSystem() {
    debugPrint("FORCE RESET INITIATED...");
    
    if (_recordingCompleter != null && !_recordingCompleter!.isCompleted) {
       _recordingCompleter!.complete(); // This breaks the 'await' in _triggerPanicSequence
    }

    _isPanicActive = false;
    _isSavingEvidence = false;
    
    if (onPanicStateChanged != null) {
      onPanicStateChanged!(false); // Immediate UI update
    }

    _internalReset();
    debugPrint("FORCE RESET COMPLETE.");
  }

  void _internalReset() {
    debugPrint("Internal System Normalizing...");
    _isPanicActive = false;
    _isBusyWithAI = false; 
    _isSavingEvidence = false;
    _recordingCompleter = null;
    
    if (onPanicStateChanged != null) onPanicStateChanged!(false);
    
    // Restart passive buffer after a short safety delay
    if (_activeController != null) {
        Future.delayed(const Duration(seconds: 2), () => _startBufferLoop());
    }
  }

  Future<void> _startBufferLoop() async {
    if (_activeController == null || !_activeController!.value.isInitialized) return;
    if (_isPanicActive || _isSavingEvidence) return; 

    if (!_activeController!.value.isRecordingVideo) {
      try { 
        await _activeController!.startVideoRecording(); 
        debugPrint("Passive Buffer Started.");
      } catch (e) { debugPrint("Failed buffer: $e"); }
    }
  }

  Future<void> _stopAndDiscardBuffer() async {
    if (_activeController != null && _activeController!.value.isRecordingVideo) {
      try { await _activeController!.stopVideoRecording(); } catch (e) {}
    }
  }

  Future<void> pauseForScanning() async {
    if (_activeController != null && _activeController!.value.isRecordingVideo) {
      try { await _activeController!.stopVideoRecording(); } catch (e) {}
    }
  }
  Future<void> resumeAfterScanning() async => await _startBufferLoop();
}