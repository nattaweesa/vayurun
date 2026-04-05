import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../services/auth_service.dart';

/// PDPA consent screen shown once after first login.
/// User must accept core terms. Marketing consent is optional.
class ConsentScreen extends StatefulWidget {
  const ConsentScreen({super.key});

  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  bool _coreConsent = false;
  bool _marketingConsent = false;
  bool _saving = false;

  Future<void> _accept() async {
    if (!_coreConsent) return;
    setState(() => _saving = true);
    try {
      await AuthService.saveConsent(marketingConsent: _marketingConsent);
      // AuthGate in main.dart will detect the updated consent and navigate automatically.
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('เกิดข้อผิดพลาด กรุณาลองใหม่')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _decline() async {
    // User declined — sign them out and return to login screen.
    await AuthService.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('นโยบายความเป็นส่วนตัว'),
        automaticallyImplyLeading: false,
        elevation: 0,
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Header ──────────────────────────────────────────────────
              const Text(
                'ก่อนเริ่มใช้งาน Vayu Run',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'กรุณาอ่านและยอมรับเงื่อนไขด้านล่างเพื่อดำเนินการต่อ',
                style: TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 20),

              // ── Policy summary box ───────────────────────────────────────
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F5F5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionTitle('ข้อมูลที่เราเก็บ'),
                        _bulletPoint('ระยะทางการวิ่งและวันเวลา'),
                        _bulletPoint('ชื่อ อีเมล และรูปโปรไฟล์จากบัญชีที่ใช้ login'),
                        _bulletPoint('ข้อมูลสุขภาพที่คุณเลือกนำเข้าจาก Apple Health'),
                        const SizedBox(height: 12),
                        _sectionTitle('วัตถุประสงค์การใช้ข้อมูล'),
                        _bulletPoint('แสดงประวัติการวิ่งของคุณ'),
                        _bulletPoint('คำนวณยอด km สำหรับ campaign การกุศล (เฉพาะที่คุณเข้าร่วม)'),
                        _bulletPoint('สรุปยอดรวม km ทั้งหมดของ campaign (ไม่เปิดเผยข้อมูลรายบุคคล)'),
                        const SizedBox(height: 12),
                        _sectionTitle('สิทธิ์ของคุณ (PDPA)'),
                        _bulletPoint('ดูและ export ข้อมูลของตัวเองได้ตลอด'),
                        _bulletPoint('ลบบัญชีและข้อมูลทั้งหมดได้ทุกเมื่อ'),
                        _bulletPoint('ถอน consent ได้ตลอด (หยุดนับ km ใน campaign ที่ยังไม่จบ)'),
                        const SizedBox(height: 12),
                        _sectionTitle('การรักษาความปลอดภัย'),
                        _bulletPoint('ข้อมูลเก็บบน Firebase (Google Cloud) ในรูปแบบที่เข้ารหัส'),
                        _bulletPoint('รูปภาพที่ใช้ OCR จะไม่ถูกบันทึกบน server'),
                        _bulletPoint('เราไม่ขายหรือแชร์ข้อมูลส่วนบุคคลให้บุคคลที่สาม'),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // ── Core consent (required) ──────────────────────────────────
              CheckboxListTile(
                value: _coreConsent,
                onChanged: (v) => setState(() => _coreConsent = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: RichText(
                  text: TextSpan(
                    style: const TextStyle(color: Colors.black87, fontSize: 14),
                    children: [
                      const TextSpan(text: 'ฉันยอมรับ '),
                      TextSpan(
                        text: 'นโยบายความเป็นส่วนตัว',
                        style: const TextStyle(
                          color: Color(0xFF0070C0),
                          decoration: TextDecoration.underline,
                        ),
                        recognizer: TapGestureRecognizer()
                          ..onTap = () {/* TODO: open privacy policy URL */},
                      ),
                      const TextSpan(text: ' และยินยอมให้เก็บข้อมูลการวิ่ง'),
                      const TextSpan(
                        text: ' *',
                        style: TextStyle(color: Colors.red),
                      ),
                    ],
                  ),
                ),
              ),

              // ── Marketing consent (optional) ─────────────────────────────
              CheckboxListTile(
                value: _marketingConsent,
                onChanged: (v) => setState(() => _marketingConsent = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'ฉันยินยอมรับข่าวสาร campaign และกิจกรรมพิเศษ (ไม่บังคับ)',
                  style: TextStyle(fontSize: 14),
                ),
              ),

              const SizedBox(height: 12),

              // ── Buttons ──────────────────────────────────────────────────
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: (_coreConsent && !_saving) ? _accept : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0070C0),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('ยอมรับและเริ่มใช้งาน',
                          style: TextStyle(fontSize: 16)),
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: TextButton(
                  onPressed: _saving ? null : _decline,
                  child: const Text(
                    'ไม่ยอมรับ (ออกจากระบบ)',
                    style: TextStyle(color: Colors.grey),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
      );

  Widget _bulletPoint(String text) => Padding(
        padding: const EdgeInsets.only(left: 8, bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('• ', style: TextStyle(fontSize: 14)),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
          ],
        ),
      );
}
