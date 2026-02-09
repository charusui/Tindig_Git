import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:open_file/open_file.dart';
import '../utils/app_colors.dart';

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  // Safety flag to prevent infinite loops/multiple simultaneous open requests
  bool _isOpeningFile = false;
  
  // SORT STATE
  bool _isNewestFirst = true;

  Future<void> _safeOpenFile(BuildContext context, String filePath) async {
    if (_isOpeningFile) return;

    setState(() {
      _isOpeningFile = true;
    });

    try {
      final file = File(filePath);
      if (await file.exists()) {
        await OpenFile.open(filePath);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                "File no longer exists on disk",
                style: TextStyle(fontSize: 18),
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              "Error opening file: $e",
              style: const TextStyle(fontSize: 18),
            ),
          ),
        );
      }
    } finally {
      // Small delay before allowing another open request to stabilize the UI
      await Future.delayed(const Duration(seconds: 1));
      if (mounted) {
        setState(() {
          _isOpeningFile = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // BACKGROUND DECORATION
          Positioned(
            top: -60,
            right: -60,
            child: Container(
              width: 300,
              height: 250,
              decoration: const BoxDecoration(
                color: AppColors.reportBg,
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(200),
                ),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // CUSTOM HEADER
                Padding(
                  padding:
                      const EdgeInsets.only(left: 16.0, top: 10, bottom: 10),
                  child: SizedBox(
                    width: 60,
                    height: 60,
                    child: IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(
                        Icons.arrow_back,
                        size: 40,
                        color: Colors.black,
                      ),
                    ),
                  ),
                ),

                // HUGE TITLE
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0),
                  child: Text(
                    "Security\nLog",
                    style: GoogleFonts.poppins(
                      fontSize: 48,
                      fontWeight: FontWeight.bold,
                      height: 1.1,
                    ),
                  ),
                ),

                const SizedBox(height: 30),

                // FILTER ROW
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        "Recordings",
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      
                      // TOGGLE SORT BUTTON
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            _isNewestFirst = !_isNewestFirst;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.grey[100],
                            borderRadius: BorderRadius.circular(30),
                          ),
                          child: Row(
                            children: [
                              Text(
                                _isNewestFirst ? "Newest" : "Oldest", // Dynamic Text
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Icon(
                                _isNewestFirst ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up, 
                                size: 30
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // LIST
                Expanded(
                  child: ValueListenableBuilder(
                    valueListenable: Hive.box('security_logs').listenable(),
                    builder: (context, Box box, _) {
                      if (box.isEmpty) {
                        return Center(
                          child: Text(
                            "No incidents found",
                            style: GoogleFonts.poppins(
                              color: Colors.grey,
                              fontSize: 24,
                            ),
                          ),
                        );
                      }

                      List<Map> logs = [];
                      for (int i = 0; i < box.length; i++) {
                        final key = box.keyAt(i);
                        final data = Map<String, dynamic>.from(box.getAt(i));
                        data['key'] = key;
                        logs.add(data);
                      }

                      // DYNAMIC SORT LOGIC
                      logs.sort((a, b) {
                        if (_isNewestFirst) {
                          return b['timestamp'].compareTo(a['timestamp']);
                        } else {
                          return a['timestamp'].compareTo(b['timestamp']);
                        }
                      });

                      return ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        itemCount: logs.length,
                        itemBuilder: (context, index) {
                          final log = logs[index];
                          return _buildBigVideoItem(context, log, box);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBigVideoItem(BuildContext context, Map log, Box box) {
    final String dateStr = log['timestamp'];
    final DateTime date = DateTime.parse(dateStr);
    final String formattedDate = DateFormat('MMM d, h:mm a').format(date);

    final String title = log['alert_type'] ?? "Security Alert";
    final bool isCritical =
        title.contains("Gemini") || title.contains("Verified");

    final String futurePath = log['evidence_future'] ?? "";
    final String pastPath = log['evidence_past'] ?? "";
    final String snapshotPath = log['snapshot_proof'] ?? "";

    final bool hasVideo = futurePath.isNotEmpty && File(futurePath).existsSync();
    final bool hasPastVideo = pastPath.isNotEmpty && File(pastPath).existsSync();
    final bool hasSnapshot = snapshotPath.isNotEmpty && File(snapshotPath).existsSync();

    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFF2F3F4),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // BIG THUMBNAIL
              GestureDetector(
                onTap: _isOpeningFile
                    ? null
                    : () {
                        if (hasVideo) {
                          _safeOpenFile(context, futurePath);
                        } else if (hasPastVideo) {
                          _safeOpenFile(context, pastPath);
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                "Video file missing",
                                style: TextStyle(fontSize: 20),
                              ),
                            ),
                          );
                        }
                      },
                child: Opacity(
                  opacity: _isOpeningFile ? 0.5 : 1.0,
                  child: Container(
                    width: 130,
                    height: 100,
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.black12),
                      image: hasSnapshot
                          ? DecorationImage(
                              image: FileImage(File(snapshotPath)),
                              fit: BoxFit.cover,
                            )
                          : null,
                    ),
                    child: Center(
                      child: Icon(
                        Icons.play_circle_fill,
                        color: (hasVideo || hasPastVideo)
                            ? Colors.red
                            : Colors.grey,
                        size: 50,
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(width: 20),

              // INFO AREA
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.replaceAll("Gemini Verified: ", ""),
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: isCritical ? Colors.red : AppColors.reportBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        isCritical ? "THEFT" : "ALERT",
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: isCritical ? Colors.white : Colors.black,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      formattedDate,
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        color: Colors.grey[800],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          const Divider(color: Colors.black12),
          const SizedBox(height: 5),

          // DELETE BUTTON
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.grey[300],
                foregroundColor: Colors.red,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text("Delete Recording?"),
                    content: const Text("This cannot be undone."),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text("Cancel"),
                      ),
                      TextButton(
                        onPressed: () async {
                          // 1. Delete Physical Files
                          try {
                            if (hasVideo) await File(futurePath).delete();
                            if (hasSnapshot) await File(snapshotPath).delete();
                            if (hasPastVideo) await File(pastPath).delete();
                          } catch (e) {
                            debugPrint("Error deleting files: $e");
                          }

                          // 2. Delete Log from Hive
                          await box.delete(log['key']);

                          if (context.mounted) {
                            Navigator.pop(ctx);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text("Log deleted")),
                            );
                          }
                        },
                        child: const Text(
                          "Delete",
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    ],
                  ),
                );
              },
              icon: const Icon(
                Icons.delete_outline,
                color: Colors.red,
                size: 24,
              ),
              label: Text(
                "DELETE LOG",
                style: GoogleFonts.poppins(
                  color: Colors.red,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}