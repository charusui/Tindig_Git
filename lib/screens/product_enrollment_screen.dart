import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter/services.dart'; 
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:image/image.dart' as img; 
import 'package:path_provider/path_provider.dart';

// SERVICES
import '../services/recognition_service.dart';
import '../services/tts_service.dart';
import '../main.dart'; 

class ProductEnrollmentScreen extends StatefulWidget {
  const ProductEnrollmentScreen({super.key});

  @override
  State<ProductEnrollmentScreen> createState() => _ProductEnrollmentScreenState();
}

class _ProductEnrollmentScreenState extends State<ProductEnrollmentScreen> {
  // --- SERVICES ---
  CameraController? _controller;
  final RecognitionService _ai = RecognitionService();
  final TtsService _tts = TtsService();
  final stt.SpeechToText _speech = stt.SpeechToText();

  // --- STATE ---
  bool _isProcessing = false;

  @override
  void initState() {
    super.initState();
    _initializeServices();
  }

  void _initializeServices() async {
    await _ai.initialize();
    
    bool available = await _speech.initialize(
      onError: (val) => debugPrint('STT Error: $val'),
      onStatus: (val) => debugPrint('STT Status: $val'),
    );
    if (!available) debugPrint("Microphone denied");

    if (cameras.isNotEmpty) {
      _controller = CameraController(
        cameras.firstWhere((c) => c.lensDirection == CameraLensDirection.back),
        ResolutionPreset.medium, 
        enableAudio: false
      );
      
      try {
        await _controller!.initialize();
        if (mounted) setState(() {});
        _tts.speak("Enrollment Mode Ready. Place item in the box and tap to capture.");
      } catch (e) {
        debugPrint("Camera Error: $e");
      }
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    _tts.stop();
    _speech.stop();
    super.dispose();
  }

  Future<void> _captureAndEnroll() async {
    if (_controller == null || !_controller!.value.isInitialized || _isProcessing) return;

    setState(() => _isProcessing = true);
    HapticFeedback.mediumImpact();

    try {
      final XFile rawImage = await _controller!.takePicture();
      
      // Process image to match ShelfAnalyzer format
      // We crop the center square so the AI sees ONLY the product, not the table/background.
      File processedFile = await _processImageForEnrollment(File(rawImage.path));

      if (mounted) {
        _showPushToTalkEnrollment(imageFile: processedFile);
      }
    } catch (e) {
      debugPrint("Capture Error: $e");
      setState(() => _isProcessing = false);
    }
  }

  // Standardize Image (Rotate & Crop)
  Future<File> _processImageForEnrollment(File rawFile) async {
    final bytes = await rawFile.readAsBytes();
    img.Image? image = img.decodeImage(bytes);

    if (image == null) return rawFile; // Fallback

    // 1. Fix Rotation (Android often saves 90deg rotated)
    image = img.bakeOrientation(image);

    // 2. Crop to Center Square (Matches the UI Overlay)
    // This removes background noise which confuses the AI
    int size = image.width < image.height ? image.width : image.height;
    int x = (image.width - size) ~/ 2;
    int y = (image.height - size) ~/ 2;
    
    img.Image cropped = img.copyCrop(image, x: x, y: y, width: size, height: size);

    // 3. Save to temp file
    final tempDir = await getTemporaryDirectory();
    final fixedFile = File('${tempDir.path}/enroll_crop_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await fixedFile.writeAsBytes(img.encodeJpg(cropped));

    return fixedFile;
  }

  void _showPushToTalkEnrollment({required File imageFile}) {
    _tts.speak("Hold red button. Say Name then Price.");
    
    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.black87,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
      builder: (ctx) {
        String statusText = "Hold to Speak";
        bool isRecording = false;
        String _recognizedTextBuffer = ""; 

        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              height: 450,
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    "New Product", 
                    style: GoogleFonts.poppins(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)
                  ),
                  const SizedBox(height: 10),
                  Text(
                    statusText,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(color: Colors.white70, fontSize: 18),
                  ),
                  if (_recognizedTextBuffer.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8.0),
                      child: Text(
                        '"$_recognizedTextBuffer"',
                        style: const TextStyle(color: Colors.greenAccent, fontSize: 16, fontStyle: FontStyle.italic),
                      ),
                    ),
                  const SizedBox(height: 30),
                  
                  // --- RED RECORD BUTTON ---
                  GestureDetector(
                    onTapDown: (_) async {
                      HapticFeedback.heavyImpact();
                      setModalState(() {
                        isRecording = true;
                        statusText = "Listening...";
                        _recognizedTextBuffer = "";
                      });
                      
                      if (_speech.isAvailable) {
                        _speech.listen(
                          onResult: (result) {
                            setModalState(() {
                              _recognizedTextBuffer = result.recognizedWords;
                            });
                          }, 
                          listenFor: const Duration(seconds: 15),
                          pauseFor: const Duration(seconds: 3),
                          partialResults: true,
                          localeId: "en_PH", 
                          cancelOnError: true,
                          listenMode: stt.ListenMode.dictation
                        );
                      }
                    },
                    onTapUp: (_) async {
                      HapticFeedback.lightImpact();
                      setModalState(() {
                        isRecording = false;
                        statusText = "Processing...";
                      });

                      await _speech.stop();
                      await Future.delayed(const Duration(milliseconds: 1000)); 
                      
                      String text = _recognizedTextBuffer.isNotEmpty ? _recognizedTextBuffer : _speech.lastRecognizedWords;

                      if (text.isNotEmpty) {
                        String name = text;
                        double price = 0.0;
                        
                        final numberRegex = RegExp(r'(\d+(\.\d+)?)');
                        final matches = numberRegex.allMatches(text);
                        
                        if (matches.isNotEmpty) {
                           String priceStr = matches.last.group(0)!;
                           price = double.tryParse(priceStr) ?? 0.0;
                           name = text.replaceAll(priceStr, '').trim();
                        }

                        // --- SAVE TO DATABASE ---
                        await _ai.enrollItem(
                          imageFile: imageFile, 
                          name: name, 
                          price: price, 
                          boxName: 'product_fingerprints'
                        );

                        // Force refresh local memory to ensure immediate recognition if we stay in app
                        await _ai.initialize(); 

                        _tts.speak("Saved $name for $price.");
                        
                        if (mounted) {
                          Navigator.pop(context); 
                          setState(() => _isProcessing = false); 
                        }
                      } else {
                        _tts.speak("I didn't hear anything. Try again.");
                        setModalState(() {
                          statusText = "Try Again. Hold to Speak.";
                        });
                      }
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 100),
                      height: isRecording ? 180 : 150,
                      width: isRecording ? 180 : 150,
                      decoration: BoxDecoration(
                        color: isRecording ? Colors.red : Colors.grey[800],
                        shape: BoxShape.circle,
                        boxShadow: [
                          if (isRecording) 
                            BoxShadow(color: Colors.red.withOpacity(0.5), blurRadius: 40, spreadRadius: 10)
                        ],
                        border: Border.all(color: Colors.white, width: 4)
                      ),
                      child: Icon(
                        isRecording ? Icons.mic : Icons.mic_none,
                        color: Colors.white,
                        size: 60,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  
                  TextButton(
                    onPressed: () {
                        setState(() => _isProcessing = false);
                        Navigator.pop(context);
                    },
                    child: Text("Cancel", style: GoogleFonts.poppins(color: Colors.white54, fontSize: 18))
                  )
                ],
              ),
            );
          }
        );
      }
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_controller == null || !_controller!.value.isInitialized) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text("Add New Item", style: GoogleFonts.poppins(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0,
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: CameraPreview(_controller!),
          ),

          // 2. Guide Overlay (Matches the Crop Logic)
          Center(
            child: Container(
              width: 300, // NOTE: Image will be cropped to this center square
              height: 300,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white.withOpacity(0.8), width: 3),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 100, spreadRadius: 100)
                ]
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Text(
                    "Keep item inside box",
                    style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16, shadows: [const Shadow(blurRadius: 2, color: Colors.black)]),
                  ),
                ),
              ),
            ),
          ),

          // 3. Main Action Button
          Positioned(
            bottom: 40, left: 20, right: 20,
            child: SizedBox(
              height: 80,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blueAccent,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  elevation: 10,
                ),
                onPressed: _captureAndEnroll,
                icon: const Icon(Icons.camera_alt, color: Colors.white, size: 30),
                label: Text(
                  "CAPTURE & ENROLL",
                  style: GoogleFonts.poppins(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),

          if (_isProcessing)
            Container(
              color: Colors.black54,
              child: const Center(child: CircularProgressIndicator(color: Colors.white)),
            ),
        ],
      ),
    );
  }
}