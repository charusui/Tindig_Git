import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:speech_to_text/speech_to_text.dart'; 
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';
import 'package:image/image.dart' as img; 
import 'package:path_provider/path_provider.dart';

// UTILS & SERVICES
import '../utils/app_colors.dart';
import '../services/recognition_service.dart';
import '../services/tts_service.dart';
import '../services/privacy_service.dart';
import '../services/security_service.dart';
import '../services/gemini_service.dart';
import '../main.dart'; 

class TransactionScreen extends StatefulWidget {
  const TransactionScreen({super.key});

  @override
  State<TransactionScreen> createState() => _TransactionScreenState();
}

class _TransactionScreenState extends State<TransactionScreen> with WidgetsBindingObserver {
  // --- 1. CORE SERVICES ---
  final RecognitionService _ai = RecognitionService();
  final TtsService _tts = TtsService();
  final stt.SpeechToText _speech = stt.SpeechToText();
  
  // --- 2. CAMERA & ML KIT STATE ---
  CameraController? _cameraController;
  ObjectDetector? _objectDetector;
  
  // --- 3. STATE FLAGS ---
  bool _isProcessing = false; 
  bool _isModalOpen = false;
  bool _isLoopActive = true; 
  
  // --- 4. DATA ---
  final List<Map<String, dynamic>> _cart = [];
  String? _currentCustomerName;
  File? _pendingProductImage; 
  
  // TEMPORARY STORAGE FOR RENAMING ITEMS
  String? _tempItemToRename;
  double? _tempItemPrice;
  
  // --- 5. FACE SCANNER STATE ---
  int _consecutiveFaceFailures = 0; 

  // --- 6. SECURITY TIMER STATE ---
  int _securityTickCounter = 0; 
  static const int _securityTriggerThreshold = 90;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initialize();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _isLoopActive = false; 
    _cameraController?.dispose();
    SecurityService().disposeController(); 
    _objectDetector?.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isModalOpen) return; 
    
    if (state == AppLifecycleState.inactive) {
      _isLoopActive = false; 
      _cameraController?.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _isLoopActive = true; 
      _initCamera();
    }
  }

  // --- INITIALIZATION ---
  void _initialize() async {
    await _ai.initialize(); 
    
    bool available = await _speech.initialize(
      onError: (val) => debugPrint('STT Error: ${val.errorMsg}'),
      onStatus: (val) => debugPrint('STT Status: $val'),
    );
    if (!available) debugPrint("Microphone denied");

    final options = ObjectDetectorOptions(
      mode: DetectionMode.single, 
      classifyObjects: true,
      multipleObjects: true
    );
    _objectDetector = ObjectDetector(options: options);

    _initCamera();
  }

  Future<void> _initCamera() async {
    if (cameras.isEmpty) return;
    if (_cameraController != null && _cameraController!.value.isInitialized) return;

    _cameraController = CameraController(
      cameras.firstWhere((c) => c.lensDirection == CameraLensDirection.back),
      ResolutionPreset.medium, 
      enableAudio: false, 
      imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
    );

    try {
      await _cameraController!.initialize();
      
      if (mounted) {
        setState(() {});
        _startFaceScanningLoop(); 
      }
    } catch (e) {
      debugPrint("Camera Init Error: $e");
    }
  }

  // Standardize Image
  Future<File> _processImageForEnrollment(File rawFile) async {
    final bytes = await rawFile.readAsBytes();
    img.Image? image = img.decodeImage(bytes);

    if (image == null) return rawFile;

    image = img.bakeOrientation(image);

    int size = image.width < image.height ? image.width : image.height;
    int x = (image.width - size) ~/ 2;
    int y = (image.height - size) ~/ 2;
    
    img.Image cropped = img.copyCrop(image, x: x, y: y, width: size, height: size);

    final tempDir = await getTemporaryDirectory();
    final fixedFile = File('${tempDir.path}/enroll_crop_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await fixedFile.writeAsBytes(img.encodeJpg(cropped));

    return fixedFile;
  }

  void _startFaceScanningLoop() async {
    _tts.speak("Scanner Ready.");
    
    while (mounted && _isLoopActive) {
      // FAST DELAY: 0.5s
      await Future.delayed(const Duration(milliseconds: 500));

      // 2. Check Locks
      if (_isModalOpen || _pendingProductImage != null || !mounted) continue;
      if (SecurityService().isPanicActive) continue;
      if (_cameraController == null || !_cameraController!.value.isInitialized) continue;
      
      // 3. SECURITY TIMER LOGIC
      if (_isProcessing) {
         _securityTickCounter = 0; 
         continue; 
      } else {
         _securityTickCounter++;
      }

      // 3. Execute Scan
      await _scanForFace(silent: true);
    }
  }

  Future<void> _scanForFace({bool silent = true}) async {
    if (_isProcessing) return;
    
    setState(() => _isProcessing = true);

    try {
      final image = await _cameraController!.takePicture();

      // PIGGYBACK TRIGGER
      if (_securityTickCounter >= _securityTriggerThreshold) {
         _securityTickCounter = 0; // Reset
         _runBackgroundSecurityCheck(image.path);
      }
      
      File processedFace = await _processImageForEnrollment(File(image.path));
      final result = await _ai.identifyItem(processedFace, boxName: 'face_fingerprints');

      if (result != null && result['match'] == true) {
        String name = result['name'];
        _consecutiveFaceFailures = 0;
        
        if (_currentCustomerName != name) {
          setState(() => _currentCustomerName = name);
          HapticFeedback.lightImpact();
          _tts.speak("Hello, $name!");
        }
      } 
      else {
        _consecutiveFaceFailures++;
        if (_consecutiveFaceFailures >= 5) { 
           if (_currentCustomerName != null) {
             setState(() => _currentCustomerName = null);
             debugPrint("Face cleared.");
           }
        }

        if (!silent) {
          _showPushToTalkEnrollment(
            imageFile: processedFace, 
            type: 'face', 
            instructions: "New Face. Hold red button and say name."
          );
          return; 
        }
      }
    } catch (e) {
       debugPrint("Face Scan Error: $e");
    } finally {
      if (mounted && !_isModalOpen) {
         setState(() => _isProcessing = false);
      }
    }
  }

  // SMART WRAPPER: Manual Enroll
  Future<void> _manualEnrollCustomer() async {
    _securityTickCounter = 0;

    if (SecurityService().isPanicActive) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Security Alert Active")));
      return;
    }

    if (_isProcessing) {
      int retries = 0;
      while (_isProcessing && retries < 12) {
        await Future.delayed(const Duration(milliseconds: 100));
        retries++;
      }
      if (_isProcessing) {
        HapticFeedback.heavyImpact();
        _tts.speak("System busy. Please tap again.");
        return; 
      }
    }

    HapticFeedback.mediumImpact();
    await _scanForFace(silent: false); 
  }

  Future<void> _scanItem() async {
    _securityTickCounter = 0;

    if (SecurityService().isPanicActive) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Security Alert Active: Scanning Disabled")));
      return;
    }

    if (_pendingProductImage != null) {
      _showPushToTalkEnrollment(
        imageFile: _pendingProductImage!, 
        type: 'product',
        instructions: "Hold red button. Say Name then Price."
      );
      return;
    }

    if (_isProcessing) {
      int retries = 0;
      while (_isProcessing && retries < 12) {
        await Future.delayed(const Duration(milliseconds: 100));
        retries++;
      }
      if (_isProcessing) {
        HapticFeedback.heavyImpact();
        _tts.speak("System busy. Please tap again.");
        return; 
      }
    }

    setState(() => _isProcessing = true);
    HapticFeedback.selectionClick();

    try {
      final image = await _cameraController!.takePicture();
      File processedProduct = await _processImageForEnrollment(File(image.path));
      final result = await _ai.identifyItem(processedProduct, boxName: 'product_fingerprints');

      if (result != null && result['match'] == true) {
        setState(() {
          _cart.add({'name': result['name'], 'price': result['price'] ?? 0.0, 'qty': 1});
        });
        _tts.speak("${result['name']} added.");
        setState(() => _isProcessing = false);
      } else {
        setState(() => _pendingProductImage = processedProduct); 
        _tts.speak("Unknown item. Tap button again to enroll.");
        setState(() => _isProcessing = false); 
      }
    } catch (e) {
      debugPrint("Scan Error: $e");
      _tts.speak("Error scanning.");
      setState(() => _isProcessing = false);
    }
  }

  // RENAME CUSTOMER
  Future<void> _renameCustomerFace() async {
    _securityTickCounter = 0; 

    if (_isProcessing) {
       int retries = 0;
       while (_isProcessing && retries < 12) {
         await Future.delayed(const Duration(milliseconds: 100));
         retries++;
       }
       if (_isProcessing) return;
    }

    setState(() => _isProcessing = true);
    HapticFeedback.mediumImpact();

    try {
      final image = await _cameraController!.takePicture();
      File processedFace = await _processImageForEnrollment(File(image.path));
      
      _showPushToTalkEnrollment(
        imageFile: processedFace, 
        type: 'rename_face', // Type for Customer
        instructions: "Say the new name."
      );
    } catch (e) {
      setState(() => _isProcessing = false);
    }
  }

  // RENAME ITEM FUNCTION
  Future<void> _renameCartItem(String oldName, double price) async {
    _securityTickCounter = 0; 

    if (_isProcessing) {
       int retries = 0;
       while (_isProcessing && retries < 12) {
         await Future.delayed(const Duration(milliseconds: 100));
         retries++;
       }
       if (_isProcessing) return;
    }

    setState(() {
       _isProcessing = true;
       // Save old details so we know what to delete/update later
       _tempItemToRename = oldName;
       _tempItemPrice = price;
    });
    
    HapticFeedback.mediumImpact();

    try {
      final image = await _cameraController!.takePicture();
      File processedProduct = await _processImageForEnrollment(File(image.path));
      
      _showPushToTalkEnrollment(
        imageFile: processedProduct, 
        type: 'rename_product', // Type for Item
        instructions: "Point at item. Say new Name."
      );
    } catch (e) {
      setState(() => _isProcessing = false);
    }
  }
  void _showPushToTalkEnrollment({
    required File imageFile, 
    required String type, 
    required String instructions
  }) {
    _isLoopActive = false; 
    _securityTickCounter = 0; 
    
    setState(() {
      _isModalOpen = true;
      _isProcessing = true;
    });
    
    _tts.speak(instructions);
    
    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.black87,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
      builder: (ctx) {
        String statusText = "Hold to Speak";
        bool isRecording = false;
        String recognizedTextBuffer = "";

        Future<void> handleStop(StateSetter setModalState) async {
            HapticFeedback.lightImpact();
            if (ctx.mounted) {
              setModalState(() {
                isRecording = false;
                statusText = "Processing...";
              });
            }

            await _speech.stop();
            await Future.delayed(const Duration(milliseconds: 1000)); 
            
            String text = recognizedTextBuffer.isNotEmpty 
                ? recognizedTextBuffer 
                : _speech.lastRecognizedWords;
            
            debugPrint("Final Text: '$text'");

            if (text.isNotEmpty) {
              if (type == 'face' || type == 'rename_face') {
                 // If renaming, remove old name first
                 if (type == 'rename_face' && _currentCustomerName != null) {
                    try {
                      await _ai.removeItem(_currentCustomerName!); 
                    } catch (e) {debugPrint("Delete Error: $e"); }
                 }

                 await _ai.enrollItem(imageFile: imageFile, name: text, price: 0, boxName: 'face_fingerprints');
                 await _ai.initialize(); 
                 
                 _tts.speak(type == 'rename_face' ? "Renamed to $text." : "Registered $text.");
                 
                 if (mounted) setState(() {
                   _currentCustomerName = text;
                   _consecutiveFaceFailures = 0;
                 });
              } 
              else if (type == 'rename_product') {
                 if (_tempItemToRename != null) {
                    // Remove old item data
                    try {
                      await _ai.removeItem(_tempItemToRename!, boxName: 'product_fingerprints');
                    } catch (e) { debugPrint("Item Delete Error: $e"); }
                    
                    // Enroll new item with OLD price (user just said name)
                    await _ai.enrollItem(
                      imageFile: imageFile, 
                      name: text, 
                      price: _tempItemPrice ?? 0.0, 
                      boxName: 'product_fingerprints'
                    );
                    await _ai.initialize();

                    // Update UI List immediately
                    if (mounted) {
                      setState(() {
                        // Find the item in cart and rename it visually
                        final index = _cart.indexWhere((item) => item['name'] == _tempItemToRename);
                        if (index != -1) {
                           _cart[index]['name'] = text;
                        }
                      });
                    }
                    _tts.speak("Item renamed to $text.");
                 }
              }
              else if (type == 'product') {
                String name = text;
                double price = 0.0;
                final numberRegex = RegExp(r'(\d+(\.\d+)?)');
                final matches = numberRegex.allMatches(text);
                
                if (matches.isNotEmpty) {
                    String priceStr = matches.last.group(0)!;
                    price = double.tryParse(priceStr) ?? 0.0;
                    name = text.replaceAll(priceStr, '').trim(); 
                }

                await _ai.enrollItem(imageFile: imageFile, name: name, price: price, boxName: 'product_fingerprints');
                await _ai.initialize(); 

                _tts.speak("Saved $name for $price.");
                if (mounted) {
                  setState(() {
                      _cart.add({'name': name, 'price': price, 'qty': 1});
                      _pendingProductImage = null;
                  });
                }
              }
              
              if (ctx.mounted) Navigator.pop(ctx); 
            } else {
              _tts.speak("I didn't hear anything. Try again.");
              if (ctx.mounted) {
                setModalState(() {
                  statusText = "Try Again. Hold to Speak.";
                });
              }
            }
        }

        return StatefulBuilder(
          builder: (context, setModalState) {
            String title = "Processing";
            if (type == 'face') title = "New Customer";
            if (type == 'rename_face') title = "Rename Customer";
            if (type == 'product') title = "New Product";
            if (type == 'rename_product') title = "Rename Product";

            return Container(
              height: 450,
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title, 
                    style: GoogleFonts.poppins(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)
                  ),
                  const SizedBox(height: 10),
                  Text(
                    statusText,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(color: Colors.white70, fontSize: 18),
                  ),
                  if (recognizedTextBuffer.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8.0),
                      child: Text('" $recognizedTextBuffer "', style: const TextStyle(color: Colors.greenAccent)),
                    ),
                  const SizedBox(height: 30),
                  
                  // --- RED RECORD BUTTON ---
                  GestureDetector(
                    onTapDown: (_) async {
                      HapticFeedback.heavyImpact();
                      await _tts.stop();
                      await _speech.cancel(); 
                      await Future.delayed(const Duration(milliseconds: 300)); 

                      if (context.mounted) {
                        setModalState(() {
                          isRecording = true;
                          statusText = "Listening...";
                          recognizedTextBuffer = "";
                        });
                      }
                      
                      if (_speech.isAvailable) {
                        _speech.listen(
                          onResult: (result) {
                             if (context.mounted) {
                               setModalState(() => recognizedTextBuffer = result.recognizedWords);
                             }
                          }, 
                          listenFor: const Duration(seconds: 15),
                          pauseFor: const Duration(seconds: 3),
                          localeId: "en_PH", 
                          listenOptions: SpeechListenOptions(
                            partialResults: true,
                            cancelOnError: true,
                            listenMode: ListenMode.dictation
                          )
                        );
                      }
                    },
                    onTapUp: (_) => handleStop(setModalState),
                    onTapCancel: () => handleStop(setModalState), 
                    
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 100),
                      height: isRecording ? 180 : 150,
                      width: isRecording ? 180 : 150,
                      decoration: BoxDecoration(
                        color: isRecording ? Colors.red : Colors.grey[800],
                        shape: BoxShape.circle,
                        boxShadow: [
                          if (isRecording) 
                            BoxShadow(color: Colors.red.withValues(alpha: 0.5), blurRadius: 40, spreadRadius: 10)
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
                       setState(() { _pendingProductImage = null; });
                       Navigator.pop(ctx);
                    },
                    child: Text("Cancel", style: GoogleFonts.poppins(color: Colors.white54, fontSize: 18))
                  )
                ],
              ),
            );
          }
        );
      }
    ).then((_) {
      if (mounted) {
        setState(() {
          _isModalOpen = false;
          _isProcessing = false;
          _isLoopActive = true; 
        });
        _startFaceScanningLoop(); 
      }
    });
  }

  void _clearTransaction() {
    _securityTickCounter = 0;
    setState(() { _cart.clear(); _currentCustomerName = null; _pendingProductImage = null; });
    HapticFeedback.mediumImpact();
    _tts.speak("Cleared.");
  }

  void _announceTotal() {
    _securityTickCounter = 0;
    HapticFeedback.lightImpact();
    if (_cart.isEmpty) {
      _tts.speak("The cart is empty.");
    } else {
      _tts.speak("Total is ${_total.toStringAsFixed(2)} pesos for ${_cart.length} items.");
    }
  }

  double get _total => _cart.fold(0, (sum, item) => sum + (item['price'] as num));

  @override
  Widget build(BuildContext context) {
    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: Opacity(
              opacity: 1.0, 
              child: CameraPreview(_cameraController!),
            ),
          ),

          // 2. Guide Overlay
          Center(
            child: Container(
              width: 300, 
              height: 300,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white.withValues(alpha: 0.3), width: 2),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),

          Positioned(
            top: 50, left: 16, right: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 50, height: 50,
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  child: const BackButton(color: Colors.black),
                ),
                
                // NAME BADGE
                GestureDetector(
                  onTap: () {
                    if (_currentCustomerName != null) {
                      setState(() => _currentCustomerName = null);
                      HapticFeedback.lightImpact();
                      _tts.speak("Customer reset.");
                    }
                  },
                  onLongPress: () {
                    _renameCustomerFace(); 
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                    child: Row(
                      children: [
                        Text(
                          _currentCustomerName != null ? "$_currentCustomerName" : "Scanning...",
                          style: GoogleFonts.poppins(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)
                        ),
                        if (_currentCustomerName != null)
                          const Padding(
                            padding: EdgeInsets.only(left: 8.0),
                            child: Icon(Icons.edit, color: Colors.white70, size: 16),
                          )
                      ],
                    ),
                  ),
                ),
                
                if (_cart.isNotEmpty)
                  Container(
                    width: 50, height: 50,
                    decoration: BoxDecoration(color: Colors.red[100], shape: BoxShape.circle),
                    child: IconButton(
                      icon: const Icon(Icons.delete_forever, color: Colors.red, size: 30),
                      onPressed: _clearTransaction,
                    ),
                  )
                else
                  const SizedBox(width: 50),
              ],
            ),
          ),

          // MANUAL ENROLL BUTTON (Always visible if empty)
          if (_cart.isEmpty && _currentCustomerName == null)
            Center(
              child: GestureDetector(
                onTap: _manualEnrollCustomer, 
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
                  decoration: BoxDecoration(
                    color: Colors.black87, 
                    borderRadius: BorderRadius.circular(40),
                    border: Border.all(color: Colors.white30, width: 2)
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.person_add, color: Colors.white, size: 50),
                      const SizedBox(height: 10),
                      Text("Enroll New\nCustomer", textAlign: TextAlign.center, style: GoogleFonts.poppins(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ),
            ),

          if (_cart.isNotEmpty)
            Positioned(
              top: 120, left: 16, right: 16, bottom: 240,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(20)),
                child: ListView.builder(
                  itemCount: _cart.length,
                  itemBuilder: (ctx, i) {
                    final item = _cart[i];
                    
                    // ADDED GESTURE DETECTOR FOR LONG PRESS
                    return GestureDetector(
                      onLongPress: () {
                         // Calls the new item rename function
                         _renameCartItem(item['name'], item['price']); 
                      },
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(item['name'], style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w600)),
                            Text("₱${item['price']}", style: const TextStyle(
                              color: AppColors.brandBlue, 
                              fontSize: 22, 
                              fontWeight: FontWeight.bold,
                              fontFamilyFallback: ['Roboto', 'Arial', 'sans-serif'], 
                            )),
                          ],
                        ),
                      ),
                    );
                  }
                ),
              ),
            ),

          Positioned(
            bottom: 30, left: 16, right: 16,
            child: Column(
              children: [
                if (_cart.isNotEmpty)
                  GestureDetector(
                    onTap: _announceTotal,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 20),
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                      decoration: BoxDecoration(
                        color: Colors.white, 
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 8, offset: const Offset(0, 4))
                        ]
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Text("TOTAL", style: GoogleFonts.poppins(fontSize: 24, fontWeight: FontWeight.bold)),
                              const SizedBox(width: 8),
                              const Icon(Icons.volume_up_rounded, size: 28, color: Colors.black54),
                            ],
                          ),
                          Text("₱${_total.toStringAsFixed(2)}", style: GoogleFonts.poppins(
                            fontSize: 32, 
                            fontWeight: FontWeight.bold, 
                            color: Colors.green
                          ).copyWith(fontFamilyFallback: ['Roboto', 'Arial', 'sans-serif'])), 
                        ],
                      ),
                    ),
                  ),

                SizedBox(
                  width: double.infinity,
                  height: 80, 
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _pendingProductImage != null ? Colors.orange : AppColors.brandBlue, 
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      elevation: 5,
                    ),
                    onPressed: _scanItem, 
                    icon: Icon(
                      _pendingProductImage != null ? Icons.mic : Icons.qr_code_scanner, 
                      color: Colors.white,
                      size: 40,
                    ),
                    label: Text(
                      _pendingProductImage != null 
                        ? "TAP TO RECORD" 
                        : (_cart.isEmpty ? "START SCAN" : "SCAN NEXT"), 
                      style: GoogleFonts.poppins(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)
                    ),
                  ),
                ),
              ],
            ),
          )
        ],
      ),
    );
  }

Future<void> _runBackgroundSecurityCheck(String sourcePath) async {
    File? evidenceFile; // Clear for report
    File? aiAnalysisFile; //  Blurred for AI

    try {
      final File original = File(sourcePath);
      if (!await original.exists()) return;

      final tempDir = await getTemporaryDirectory();
      final String timestamp = DateTime.now().millisecondsSinceEpoch.toString();
      
      // 1. Evidence (Clear)
      final String evidencePath = '${tempDir.path}/evidence_$timestamp.jpg';
      evidenceFile = await original.copy(evidencePath);

      // 2. AI Copy (Blurred)
      final String aiPath = '${tempDir.path}/ai_temp_$timestamp.jpg';
      aiAnalysisFile = await evidenceFile.copy(aiPath);
      
      // Apply Privacy Filter to AI Copy
      aiAnalysisFile = await PrivacyService.blurFaces(aiAnalysisFile);

      debugPrint("Sending Anonymized Snapshot to Gemini...");
      bool isTheft = await GeminiService().verifyTheftSuspicion(aiAnalysisFile);

      if (isTheft) {
        debugPrint("THEFT CONFIRMED! TRIGGERING PANIC.");
        // Pass Clear Evidence to Security Service
        SecurityService().triggerManualPanic(evidencePath: evidenceFile.path); 
      } else {
        debugPrint("Security Check Clean.");
        if (await evidenceFile.exists()) await evidenceFile.delete();
      }

    } catch (e) {
      debugPrint("Background Check Error: $e");
      if (evidenceFile != null && await evidenceFile.exists()) {
        await evidenceFile.delete();
      }
    } finally {
      // 3. Always delete the blurred file
      if (aiAnalysisFile != null && await aiAnalysisFile.exists()) {
        await aiAnalysisFile.delete();
      }
    }
  }
}