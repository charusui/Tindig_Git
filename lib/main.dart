import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart'; 
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'screens/welcome_screen.dart';
import 'utils/app_colors.dart';
import 'widgets/security/global_panic_wrapper.dart'; 

// Global camera list
late List<CameraDescription> cameras;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // 1. LOAD .ENV (Must be the very first thing after binding)
  try {
    await dotenv.load(fileName: ".env");
    debugPrint(".env file loaded successfully");
  } catch (e) {
    debugPrint("Error loading .env file: $e");
  }

  // 2. Initialize Hive
  await Hive.initFlutter();
  
  // 3. OPEN BOXES
  await Hive.openBox('product_fingerprints'); 
  await Hive.openBox('shopping_list');         
  await Hive.openBox('face_fingerprints');     
  await Hive.openBox('security_logs');         

  // 4. Request Permissions Early 
  await [Permission.camera, Permission.microphone].request();

  // 5. Initialize Camera
  try {
    cameras = await availableCameras();
  } on CameraException catch (e) {
    debugPrint('Camera Error: $e');
  }

  runApp(const TindigApp());
}

class TindigApp extends StatelessWidget {
  const TindigApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tindig',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: AppColors.background,
        textTheme: GoogleFonts.poppinsTextTheme().apply(
          bodyColor: AppColors.textMain,
          displayColor: AppColors.textMain,
        ),
      ),
      builder: (context, child) {
        return GlobalPanicWrapper(child: child ?? const SizedBox());
      },
      home: const WelcomeScreen(),
    );
  }
}