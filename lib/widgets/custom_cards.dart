import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../utils/app_colors.dart';

class GetStartedCard extends StatelessWidget {
  const GetStartedCard({super.key});

  @override
  Widget build(BuildContext context) {
    // 1. Use ClipRRect for rounded corners on the image itself
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      // 2. Use Image.asset directly instead of a Container decoration
      child: Image.asset(
        'assets/get_started_button.png',
        // 3. fitWidth ensures it fills horizontal space but keeps aspect ratio height
        fit: BoxFit.fitWidth,
        width: double.infinity, 
      ),
    );
  }
}

class ToolCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final Color bgColor;
  final Color blobColor;
  final VoidCallback onTap;

  const ToolCard({super.key, required this.title, required this.subtitle, required this.bgColor, required this.blobColor, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(color: bgColor),
          child: Stack(
            children: [
              Positioned(bottom: -30, right: -30, child: Container(width: 130, height: 130, decoration: BoxDecoration(color: blobColor.withOpacity(0.5), shape: BoxShape.circle))),
              Positioned(bottom: 40, right: -40, child: Container(width: 100, height: 100, decoration: BoxDecoration(color: blobColor.withOpacity(0.5), shape: BoxShape.circle))),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 12.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(title, style: GoogleFonts.poppins(fontSize: 22, fontWeight: FontWeight.w600, color: AppColors.textMain.withOpacity(0.9))),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.only(right: 50.0),
                      child: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textMain.withOpacity(0.6), height: 1.2, fontWeight: FontWeight.w500)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}