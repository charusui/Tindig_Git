import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../utils/app_colors.dart';
import '../widgets/custom_cards.dart';
import 'transaction_screen.dart';
import 'inventory_screen.dart';
import 'report_screen.dart';
import 'money_validator_screen.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24.0, 10.0, 24.0, 10.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. LOGO
              Semantics(
                label: "Tindig Application Logo",
                image: true,
                child: Image.asset('assets/tindig.png', height: 45, errorBuilder: (c, o, s) => const Icon(Icons.broken_image, size: 45)),
              ), 
              const SizedBox(height: 15),
              
              // 2. HEADLINE
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Semantics(
                  header: true,
                  child: Text("Welcome to\nTindig", style: GoogleFonts.poppins(fontSize: 38, fontWeight: FontWeight.w700, height: 1.1)),
                ),
              ),
              
              const SizedBox(height: 15),

              // 3. ROW LAYOUT: Text (Smaller) + Button (Bigger)
              Expanded(
                flex: 5, 
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // LEFT: Description Text (40% width)
                    Expanded(
                      flex: 4, 
                      child: Semantics(
                        label: "App Description",
                        child: Text(
                          "Tindig is an assistive AI wearable empowering visually impaired Filipino vendors to independently manage transactions.",
                          style: GoogleFonts.poppins(
                            color: AppColors.textGrey, 
                            fontSize: 13, 
                            height: 1.4, 
                            fontWeight: FontWeight.w500
                          ),
                        ),
                      ),
                    ),
                    
                    const SizedBox(width: 15), 

                    // RIGHT: Get Started Button (60% width)
                    Expanded(
                      flex: 6, 
                      child: Semantics(
                        button: true,
                        label: "Get Started",
                        hint: "Double tap to open the live transaction scanner",
                        child: GestureDetector(
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TransactionScreen())), 
                          child: const GetStartedCard()
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              
              const SizedBox(height: 20),
              
              Semantics(
                header: true,
                child: const Text("Tools", style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700))
              ),
              
              const SizedBox(height: 10),
              
              // 4. TOOLS SECTION
              Expanded(
                flex: 3, 
                child: Semantics(
                  button: true,
                  label: "Inventory Session",
                  hint: "Point and double-tap to automatically track your stock",
                  child: ToolCard(
                    title: "Inventory Session", 
                    subtitle: "Point and double-tap to automatically track your stock.", 
                    bgColor: AppColors.inventoryBg, 
                    blobColor: AppColors.inventoryBlob, 
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InventoryScreen()))
                  ),
                )
              ),
              const SizedBox(height: 10),
              
              Expanded(
                flex: 3, 
                child: Semantics(
                  button: true,
                  label: "Report",
                  hint: "View saved video evidences and structured reports",
                  child: ToolCard(
                    title: "Report", 
                    subtitle: "Saved video evidences into structured reports.", 
                    bgColor: AppColors.reportBg, 
                    blobColor: AppColors.reportBlob, 
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReportScreen()))
                  ),
                )
              ),
              const SizedBox(height: 10),
              
              Expanded(
                flex: 3, 
                child: Semantics(
                  button: true,
                  label: "Money Validator",
                  hint: "Scan bills and get instant currency sums",
                  child: ToolCard(
                    title: "Money Validator", 
                    subtitle: "Provides instant currency summing and scans a bill.", 
                    bgColor: AppColors.moneyBg, 
                    blobColor: AppColors.moneyBlob, 
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MoneyValidatorScreen()))
                  ),
                )
              ),
              const SizedBox(height: 5),
            ],
          ),
        ),
      ),
    );
  }
}