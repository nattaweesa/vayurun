import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'minimax_vision_service.dart';
import 'run_repo.dart';

class ScreenshotImportScreen extends StatefulWidget {
  const ScreenshotImportScreen({super.key});

  @override
  State<ScreenshotImportScreen> createState() => _ScreenshotImportScreenState();
}

class _ScreenshotImportScreenState extends State<ScreenshotImportScreen> {
  static const ktbBlue = Color(0xFF0070C0);
  static const _minDistanceKm = 0.1;
  static const _maxDistanceKm = 120.0;

  File? _imageFile;
  bool _analyzing = false;
  VisionResult? _result;

  String _userSafeError(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'เกิดข้อผิดพลาด กรุณาลองใหม่';
    final lower = raw.toLowerCase();
    if (lower.contains('401') ||
        lower.contains('unauthorized') ||
        lower.contains('auth')) {
      return 'API key ไม่ถูกต้องหรือหมดอายุ กรุณาตรวจสอบอีกครั้ง';
    }
    if (lower.contains('network') || lower.contains('socket')) {
      return 'เชื่อมต่อเครือข่ายไม่สำเร็จ กรุณาลองใหม่';
    }
    if (lower.contains('api error')) {
      return 'บริการวิเคราะห์ภาพไม่พร้อมใช้งานชั่วคราว กรุณาลองใหม่';
    }
    return raw.length > 140 ? '${raw.substring(0, 140)}...' : raw;
  }

  String? _distanceValidationError(double km) {
    if (km.isNaN || km.isInfinite || km <= 0) {
      return 'ค่าระยะทางไม่ถูกต้อง กรุณาเลือกภาพใหม่';
    }
    if (km < _minDistanceKm) {
      return 'ระยะทางน้อยเกินไป (< ${_minDistanceKm.toStringAsFixed(1)} km)';
    }
    if (km > _maxDistanceKm) {
      return 'ระยะทางสูงผิดปกติ (> ${_maxDistanceKm.toStringAsFixed(0)} km)';
    }
    return null;
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (picked == null) return;
    setState(() {
      _imageFile = File(picked.path);
      _result = null;
    });
  }

  Future<void> _analyze() async {
    if (_imageFile == null) return;
    setState(() {
      _analyzing = true;
      _result = null;
    });

    final result = await MinimaxVisionService.extractDistance(_imageFile!);

    if (!mounted) return;
    setState(() {
      _analyzing = false;
      _result = result;
    });

    if (result.success) {
      final km = result.distanceKm!;
      final validationError = _distanceValidationError(km);
      if (validationError != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(validationError),
            backgroundColor: Colors.orange.shade800,
          ),
        );
        return;
      }
      _showConfirmDialog(result);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_userSafeError(result.error)),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _showConfirmDialog(VisionResult result) async {
    final km = result.distanceKm!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('ยืนยันการนำเข้า'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.directions_run, size: 48, color: ktbBlue),
            const SizedBox(height: 12),
            Text(
              '${km.toStringAsFixed(2)} km',
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                color: ktbBlue,
              ),
            ),
            if (result.originalValue != null &&
                result.originalValue != '$km km')
              Text(
                '(จากภาพ: ${result.originalValue})',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
              ),
            const SizedBox(height: 8),
            const Text(
              'บันทึกระยะทางนี้ลงประวัติ?',
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: ktbBlue),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('บันทึก', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    await _save(km);
  }

  Future<void> _save(double distanceKm) async {
    final validationError = _distanceValidationError(distanceKm);
    if (validationError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(validationError),
          backgroundColor: Colors.orange.shade800,
        ),
      );
      return;
    }

    final now = DateTime.now();
    await RunRepo.importFromAppleHealth(
      startAt: now.subtract(const Duration(minutes: 1)),
      endAt: now,
      distanceM: distanceKm * 1000.0,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('บันทึกสำเร็จ')),
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FB),
      appBar: AppBar(
        title: const Text('นำเข้าจากภาพหน้าจอ'),
        backgroundColor: ktbBlue,
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: ktbBlue.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: ktbBlue.withValues(alpha: 0.25)),
                  ),
                  child: Text(
                    'Provider: ${MinimaxVisionService.activeProvider}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: ktbBlue,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Image preview / placeholder
            GestureDetector(
              onTap: _pickImage,
              child: Container(
                height: 260,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: ktbBlue.withValues(alpha: 0.3),
                    width: 1.5,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: _imageFile != null
                    ? Image.file(_imageFile!, fit: BoxFit.contain)
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.add_photo_alternate_outlined,
                            size: 56,
                            color: ktbBlue.withValues(alpha: 0.5),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'แตะเพื่อเลือกภาพหน้าจอ\nจาก Strava, Apple Fitness หรือแอปวิ่งอื่นๆ',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.grey.shade500,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
              ),
            ),

            const SizedBox(height: 16),

            // Pick button
            OutlinedButton.icon(
              onPressed: _pickImage,
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(
                _imageFile == null ? 'เลือกภาพ' : 'เปลี่ยนภาพ',
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: ktbBlue,
                side: const BorderSide(color: ktbBlue),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),

            const SizedBox(height: 12),

            // Analyze button
            ElevatedButton.icon(
              onPressed: (_imageFile != null && !_analyzing) ? _analyze : null,
              icon: _analyzing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2.5,
                      ),
                    )
                  : const Icon(Icons.auto_awesome),
              label: Text(_analyzing ? 'กำลังวิเคราะห์...' : 'วิเคราะห์ระยะทาง'),
              style: ElevatedButton.styleFrom(
                backgroundColor: ktbBlue,
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.grey.shade300,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),

            // Result chip
            if (_result != null && _result!.success) ...[
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.green.shade200),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle, color: Colors.green),
                    const SizedBox(width: 12),
                    Text(
                      'พบ ${_result!.distanceKm!.toStringAsFixed(2)} km',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
