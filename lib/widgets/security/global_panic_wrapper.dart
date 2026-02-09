import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection; 
import '../../services/security_service.dart';

class GlobalPanicWrapper extends StatefulWidget {
  final Widget child;
  const GlobalPanicWrapper({super.key, required this.child});

  @override
  State<GlobalPanicWrapper> createState() => _GlobalPanicWrapperState();
}

class _GlobalPanicWrapperState extends State<GlobalPanicWrapper> {
  bool _showFakeClock = false;
  
  // NATIVE CHANNEL (Must match Kotlin exactly)
  static const platform = MethodChannel('com.tindig.security/volume');
  
  int _pressCount = 0;
  DateTime? _lastPressTime;

  @override
  void initState() {
    super.initState();
    
    // 1. LISTEN TO NATIVE KOTLIN CHANNEL
    platform.setMethodCallHandler(_handleNativeVolumeClick);

    // 2. LISTEN TO PANIC STATE
    SecurityService().onPanicStateChanged = (isActive) {
      debugPrint("Panic State Updated: $isActive");
      if (mounted) setState(() => _showFakeClock = isActive);
    };
  }

  /// Handles the signal coming from MainActivity.kt
  Future<void> _handleNativeVolumeClick(MethodCall call) async {
    debugPrint("Received Native Signal: ${call.method}"); 

    if (call.method == 'volume_up' || call.method == 'volume_down') {
      _processClick();
    }
  }

  void _processClick() {
    final now = DateTime.now();
    
    // Reset if it's been more than 1 second since last click
    if (_lastPressTime == null || now.difference(_lastPressTime!) > const Duration(seconds: 1)) {
      _pressCount = 1;
      debugPrint("Sequence Started (1/3)"); 
    } else {
      _pressCount++;
      debugPrint("Click $_pressCount/3"); 
    }
    _lastPressTime = now;
    
    if (_pressCount >= 3) {
      _pressCount = 0; // Reset counter immediately
      
      // Check current state to Decide Action
      if (_showFakeClock) {
        debugPrint("DEACTIVATING Panic Mode via Volume Buttons..."); 
        SecurityService().resetSystem();
        // Optional: Provide haptic feedback for success
        HapticFeedback.heavyImpact(); 
      } else {
        debugPrint("ACTIVATING Panic Mode via Volume Buttons...");
        SecurityService().triggerManualPanic();
        // Optional: Provide haptic feedback for success
        HapticFeedback.heavyImpact();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        // 1. THE REAL APP (Only show if panic is OFF)
        if (!_showFakeClock) Positioned.fill(child: widget.child),
        
        // 2. THE FAKE CLOCK OVERLAY (Panic Mode)
        if (_showFakeClock)
          Positioned.fill(
            child: GestureDetector(
              onLongPress: () {
                // 3. EXIT STRATEGY: Long Press Touch to Unlock (Backup)
                HapticFeedback.heavyImpact(); 
                debugPrint("System Reset via Touch Long Press");
                SecurityService().resetSystem();
              },
              child: Container(
                color: Colors.black,
                alignment: Alignment.center,
                child: StreamBuilder(
                  stream: Stream.periodic(const Duration(seconds: 1)),
                  builder: (context, snapshot) {
                    return Text(
                      DateFormat('HH:mm').format(DateTime.now()),
                      style: const TextStyle(
                        color: Color(0xFF222222), // Dark grey (Always On Display look)
                        fontSize: 100, 
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Courier',
                        decoration: TextDecoration.none,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}