import 'dart:async'; 
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:flutter/services.dart';

// SERVICES
import '../utils/app_colors.dart';
import '../services/recognition_service.dart';
import '../services/tts_service.dart';
import '../services/gemini_service.dart';
import '../services/shelf_analyzer_service.dart';
import '../main.dart';
import 'product_enrollment_screen.dart'; 

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  Key _cameraKey = UniqueKey(); 

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        toolbarHeight: 80,
        backgroundColor: Colors.white,
        elevation: 0,
        leadingWidth: 80,
        leading: Semantics(
          label: "Go Back to Home",
          button: true,
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const BackButton(color: Colors.white),
            ),
          ),
        ),
        actions: [
          Semantics(
            label: "Clear Entire Shopping List",
            button: true,
            child: Padding(
              padding: const EdgeInsets.only(right: 16.0),
              child: IconButton(
                iconSize: 40,
                icon: const Icon(Icons.delete_forever, color: Colors.red),
                onPressed: () => _confirmClear(context),
              ),
            ),
          )
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // --- HEADER & ADD BUTTON ---
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 10),
            child: Row( 
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    "Inventory", 
                    style: GoogleFonts.poppins(fontSize: 42, fontWeight: FontWeight.bold, color: Colors.black)
                  ),
                ),
                Semantics(
                  label: "Add New Item Manually",
                  button: true,
                  child: GestureDetector(
                    onTap: () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => const ProductEnrollmentScreen()));
                      if (!mounted) return;
                      setState(() { _cameraKey = UniqueKey(); });
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text("Database Updated! Ready to Scan."), duration: Duration(seconds: 1))
                      );
                    },
                    child: Container(
                      width: 70, height: 70,
                      decoration: const BoxDecoration(color: AppColors.brandBlue, shape: BoxShape.circle),
                      child: const Icon(Icons.add, color: Colors.white, size: 50),
                    ),
                  ),
                )
              ],
            ),
          ),
          
          const SizedBox(height: 10),
          
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0),
            child: Text(
              "Your Shopping List:",
              style: GoogleFonts.poppins(fontSize: 26, fontWeight: FontWeight.w600, color: Colors.black87)
            ),
          ),
          
          // --- LIST VIEW ---
          Expanded(
            child: ValueListenableBuilder(
              valueListenable: Hive.box('shopping_list').listenable(),
              builder: (context, Box box, widget) {
                if (box.isEmpty) {
                  return Center(
                    child: Semantics(
                      label: "List is empty. You are all set.",
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.check_circle_outline, size: 120, color: Colors.green[100]),
                          const SizedBox(height: 20),
                          Text("List is Empty", style: GoogleFonts.poppins(color: Colors.grey, fontSize: 30)),
                        ],
                      ),
                    ),
                  );
                }

                List<Map> items = [];
                for (int i = 0; i < box.length; i++) {
                  final key = box.keyAt(i);
                  final data = box.getAt(i) as Map;
                  items.add({...data, 'key': key});
                }
                items.sort((a, b) => _extractCount(a['status']).compareTo(_extractCount(b['status'])));

                return ListView.builder(
                  padding: const EdgeInsets.all(20),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    
                    return Semantics(
                      label: "${item['name']}, ${item['status']}. Swipe to delete.",
                      container: true,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 24.0), 
                        child: Dismissible(
                          key: Key(item['key'].toString()),
                          onDismissed: (_) {
                             box.delete(item['key']);
                             HapticFeedback.mediumImpact();
                          },
                          background: Container(
                            decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(20)),
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 30),
                            child: const Icon(Icons.delete, color: Colors.white, size: 50)
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: Colors.grey[100],
                              border: Border.all(color: Colors.black26, width: 2),
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // ROW 1: TEXT ONLY
                                Text(
                                  item['name'],
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 32, height: 1.1)
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  item['status'] ?? "Low Stock",
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 24, color: Colors.black87, fontWeight: FontWeight.w500)
                                ),
                                
                                const SizedBox(height: 24),
                                const Divider(height: 1, thickness: 2, color: Colors.black12),
                                const SizedBox(height: 20),

                                // ROW 2: BUTTONS (-  +  ✓)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                  children: [
                                    // 1. MINUS BUTTON
                                    _buildActionButton(
                                      icon: Icons.remove, 
                                      color: Colors.orange, 
                                      label: "Decrease Count",
                                      onTap: () => _updateCount(box, item['key'], item, -1)
                                    ),
                                    
                                    // 2. PLUS BUTTON
                                    _buildActionButton(
                                      icon: Icons.add, 
                                      color: Colors.blue, 
                                      label: "Increase Count",
                                      onTap: () => _updateCount(box, item['key'], item, 1)
                                    ),

                                    // 3. DONE BUTTON (Restored)
                                    _buildActionButton(
                                      icon: Icons.check, 
                                      color: Colors.green, 
                                      label: "Mark as Done",
                                      onTap: () {
                                        box.delete(item['key']);
                                        HapticFeedback.mediumImpact();
                                      }
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          
          // --- BOTTOM BUTTONS ---
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 20, offset: const Offset(0, -5))]
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: double.infinity,
                  height: 90,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      side: const BorderSide(color: Colors.black, width: 4),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                      elevation: 0,
                    ),
                    onPressed: () => Navigator.push(context, MaterialPageRoute(
                      builder: (_) => InventorySessionCamera(key: _cameraKey, mode: 'manual')
                    )),
                    icon: const Icon(Icons.camera_alt, size: 40),
                    label: Text("OFFLINE SCAN\n(Fast Count)", textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 22, fontWeight: FontWeight.bold)),
                  ),
                ),
                
                const SizedBox(height: 20),
                
                SizedBox(
                  width: double.infinity,
                  height: 90,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.black,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                      elevation: 10,
                    ),
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InventorySessionCamera(mode: 'gemini'))),
                    icon: const Icon(Icons.videocam, color: AppColors.brandBlue, size: 40),
                    label: Text("AI VIDEO AUDIT\n(Full Shelf Scan)", textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 22, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          )
        ],
      ),
    );
  }

  // Bigger Buttons for Visibility
  Widget _buildActionButton({required IconData icon, required Color color, required String label, required VoidCallback onTap}) {
    return Container(
      width: 80, // Slightly adjusted width to fit 3 buttons evenly
      height: 70, 
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: color, width: 4),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: color.withOpacity(0.2), blurRadius: 10, offset: const Offset(0, 4))]
      ),
      child: Semantics(
        label: label,
        button: true,
        child: IconButton(
          icon: Icon(icon, color: color, size: 40),
          onPressed: onTap,
        ),
      ),
    );
  }

  void _updateCount(Box box, dynamic key, Map data, int change) {
    int current = _extractCount(data['status']);
    int newCount = current + change;
    if (newCount < 0) newCount = 0; 
    
    box.put(key, {
      ...data,
      'status': "In Stock ($newCount)",
    });
    HapticFeedback.selectionClick();
  }

  void _confirmClear(BuildContext context) {
    HapticFeedback.heavyImpact();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Clear All?", style: TextStyle(fontSize: 28)),
        content: const Text("This deletes your entire shopping list.", style: TextStyle(fontSize: 22)),
        actionsPadding: const EdgeInsets.all(20),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel", style: TextStyle(fontSize: 24))
          ),
          TextButton(
            onPressed: () {
              Hive.box('shopping_list').clear();
              Navigator.pop(ctx);
            },
            child: const Text("DELETE", style: TextStyle(color: Colors.red, fontSize: 24, fontWeight: FontWeight.bold))
          )
        ],
      )
    );
  }

  int _extractCount(String? status) {
    if (status == null) return 999;
    final regex = RegExp(r'\((\d+)\)');
    final match = regex.firstMatch(status);
    if (match != null) {
      return int.parse(match.group(1)!);
    }
    return 0;
  }
}

class InventorySessionCamera extends StatefulWidget {
  final String mode; 
  const InventorySessionCamera({super.key, this.mode = 'manual'});

  @override
  State<InventorySessionCamera> createState() => _InventorySessionCameraState();
}

class _InventorySessionCameraState extends State<InventorySessionCamera> {
  final RecognitionService _tflite = RecognitionService();
  final ShelfAnalyzerService _shelfAnalyzer = ShelfAnalyzerService();
  final GeminiService _gemini = GeminiService();
  final TtsService _tts = TtsService();
  final Box _shoppingListBox = Hive.box('shopping_list');

  CameraController? _cameraController;
  bool _isProcessing = false;
  bool _isRecording = false;
  
  @override
  void initState() {
    super.initState();
    _initialize();
  }

  void _initialize() async {
    await _tflite.initialize(); 
    await _shelfAnalyzer.initialize(); 
    debugPrint("Inventory Scanner: Database Reloaded");
    
    ResolutionPreset smartPreset = widget.mode == 'manual' ? ResolutionPreset.high : ResolutionPreset.medium;

    if (cameras.isNotEmpty) {
      _cameraController = CameraController(cameras[0], smartPreset, enableAudio: false);
      try {
        await _cameraController!.initialize();
        if (mounted) {
          setState(() {});
          _speakInstructions();
        }
      } catch (e) {
        debugPrint("Camera Init Error: $e");
      }
    }
  }

  void _speakInstructions() {
    String intro = widget.mode == 'gemini'
      ? "Video Mode. Double tap anywhere to start recording."
      : "Offline Scan Mode. Point at shelf and Double tap anywhere to count.";
    _tts.speak(intro);
  }

  @override
  void dispose() {
    _cameraController?.dispose();
    _shelfAnalyzer.dispose();
    super.dispose();
  }

  Future<void> _handleDoubleTapAction() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized || _isProcessing) return;

    if (widget.mode == 'gemini') {
      if (_isRecording) {
        await _stopAndAnalyzeVideo();
      } else {
        await _startRecording();
      }
    } else {
      await _processOfflineShelfScan();
    }
  }

  Future<void> _processOfflineShelfScan() async {
    if (!mounted) return;
    setState(() => _isProcessing = true);
    await _tts.speak("Processing. Please wait.");
    HapticFeedback.heavyImpact();

    try {
       final XFile photo = await _cameraController!.takePicture();
       if (!mounted) return;
       
       Map<String, int> counts = await _shelfAnalyzer.analyzeShelfPhoto(File(photo.path));
       if (!mounted) return;

       if (counts.isEmpty) {
         await _tts.speak("Zero known items found. Try moving closer.");
       } else {
         String report = "";
         counts.forEach((name, qty) {
            report += "$qty $name. ";
            _incrementStock(name, qty);
         });
         
         await _tts.speak("Success. Found: $report");
         if (mounted) _showShelfResultDialog(counts);
       }
    } catch (e) {
       debugPrint("Scan Error: $e");
       await _tts.speak("Error. Please try again.");
    } finally {
       if (mounted) setState(() => _isProcessing = false);
    }
  }

  void _incrementStock(String name, int qtyToAdd) {
      dynamic existingKey;
      int currentQty = 0;
      for (var key in _shoppingListBox.keys) {
        var item = _shoppingListBox.get(key) as Map;
        if (item['name'] == name) {
          existingKey = key;
          String status = item['status'] ?? "";
          final match = RegExp(r'\((\d+)\)').firstMatch(status);
          if (match != null) currentQty = int.parse(match.group(1)!);
          break;
        }
      }
      
      int newTotal = currentQty + qtyToAdd;
      var data = {'name': name, 'status': "In Stock ($newTotal)", 'date': DateTime.now().toString()};
      
      if (existingKey != null) {
        _shoppingListBox.put(existingKey, data);
      } else {
        _shoppingListBox.add(data);
      }
  }

  void _showShelfResultDialog(Map<String, int> counts) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text("Scan Results", style: GoogleFonts.poppins(fontSize: 32, fontWeight: FontWeight.bold)),
            const SizedBox(height: 20),
            Expanded(
              child: ListView(
                children: counts.entries.map((e) => ListTile(
                  title: Text(e.key, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  trailing: Container(
                      padding: const EdgeInsets.all(15),
                      decoration: const BoxDecoration(color: Colors.green, shape: BoxShape.circle),
                      child: Text(e.value.toString(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20)),
                  ),
                )).toList(),
              ),
            ),
            SizedBox(
              width: double.infinity,
              height: 70,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15))),
                child: const Text("CLOSE", style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
              ),
            )
          ],
        ),
      ),
    );
  }

  Future<void> _startRecording() async {
    try {
      await _cameraController!.startVideoRecording();
      if (mounted) setState(() => _isRecording = true);
      HapticFeedback.heavyImpact();
      _tts.speak("Recording started. Pan the camera slowly.");
      
      Future.delayed(const Duration(seconds: 60), () {
        if (mounted && _isRecording) {
          _tts.speak("Time limit reached.");
          _stopAndAnalyzeVideo();
        }
      });
    } catch (e) {
      debugPrint("Video Start Error: $e");
    }
  }

  Future<void> _stopAndAnalyzeVideo() async {
    if (!mounted) return;
    setState(() { _isRecording = false; _isProcessing = true; });
    HapticFeedback.heavyImpact();
    _tts.speak("Analysis in progress. This may take a moment.");

    try {
      XFile videoFile = await _cameraController!.stopVideoRecording();
      
      if (!mounted) return;
      var results = await _gemini.analyzeShelfVideo(File(videoFile.path));
      
      if (!mounted) return;
      
      if (results.isEmpty) results = [{'name': 'No Items', 'estimated_count': 0}];
      if (mounted) _showVideoResults(results);
    } catch (e) { 
      if (mounted) _tts.speak("Analysis failed."); 
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  void _showVideoResults(List<dynamic> items) {
    _tts.speak("Analysis complete. Found ${items.length} item types. Press Save All to add to inventory.");
    
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.85, 
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Text("AI Report", style: GoogleFonts.poppins(fontSize: 32, fontWeight: FontWeight.bold)),
              
              const SizedBox(height: 20),
              
              SizedBox(
                width: double.infinity,
                height: 80,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green, 
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    elevation: 5,
                  ),
                  onPressed: () {
                      int totalAdded = 0;
                      for (var item in items) {
                        int qty = item['estimated_count'] is int ? item['estimated_count'] : 1;
                        if (item['name'] != 'No Items') {
                          _incrementStock(item['name'], qty);
                          totalAdded++;
                        }
                      }
                      HapticFeedback.heavyImpact();
                      _tts.speak("Saved all $totalAdded items to inventory.");
                      Navigator.pop(context); 
                  },
                  icon: const Icon(Icons.save_alt, size: 40),
                  label: Text("SAVE ALL ITEMS", style: GoogleFonts.poppins(fontSize: 24, fontWeight: FontWeight.bold)),
                ),
              ),

              const SizedBox(height: 20),
              
              Expanded(
                child: ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (c, i) => Card(
                    margin: const EdgeInsets.only(bottom: 16),
                    elevation: 4,
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(16),
                      title: Text(items[i]['name'], style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                      subtitle: Text("Est: ${items[i]['estimated_count']}", style: const TextStyle(fontSize: 20)),
                      trailing: IconButton(
                        icon: const Icon(Icons.add_circle, color: Colors.blueGrey, size: 50),
                        onPressed: () {
                           int qty = items[i]['estimated_count'] is int ? items[i]['estimated_count'] : 1;
                           _incrementStock(items[i]['name'], qty);
                           _tts.speak("Added ${items[i]['name']}");
                           HapticFeedback.mediumImpact();
                        },
                      ),
                    ),
                  )
                ),
              ),
              
              const SizedBox(height: 10),
              
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text("DISCARD & CLOSE", style: TextStyle(color: Colors.red, fontSize: 20, fontWeight: FontWeight.bold)),
              )
            ],
          ),
        ),
      )
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () {
            HapticFeedback.lightImpact();
            _speakInstructions();
        },
        onDoubleTap: _handleDoubleTapAction,
        child: Stack(
          children: [
            Positioned.fill(child: CameraPreview(_cameraController!)),
            
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: _isRecording ? Colors.red : Colors.yellow, width: 4)
              ),
            ),

            Positioned(
              top: 50, left: 20,
              child: Semantics(
                label: "Go Back",
                button: true,
                child: GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 80, height: 80,
                    decoration: BoxDecoration(
                      color: Colors.black,
                      border: Border.all(color: Colors.white, width: 2),
                      shape: BoxShape.circle
                    ),
                    child: const Icon(Icons.arrow_back, color: Colors.white, size: 40),
                  ),
                ),
              ),
            ),

            if (_isRecording)
              Positioned(
                top: 50, right: 20,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
                  decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(30), border: Border.all(color: Colors.white, width: 3)),
                  child: Text("REC", style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 24)),
                ),
              ),

            if (!_isProcessing)
              Positioned(
                bottom: 0, left: 0, right: 0,
                child: Container(
                  padding: const EdgeInsets.all(40),
                  color: _isRecording ? Colors.red.withOpacity(0.9) : Colors.black.withOpacity(0.85),
                  child: Text(
                    widget.mode == 'gemini'
                      ? (_isRecording ? "Double-Tap to\nSTOP" : "Double-Tap to\nRECORD")
                      : "Double-Tap to\nSCAN",
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold, height: 1.2)
                  ),
                ),
              ),
            
            if (_isProcessing)
              Container(
                color: Colors.black87,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(color: Colors.white, strokeWidth: 6),
                      const SizedBox(height: 30),
                      Text("Analyzing...", style: GoogleFonts.poppins(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold))
                    ],
                  ),
                ),
              )
          ],
        ),
      ),
    );
  }
}