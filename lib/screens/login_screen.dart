import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import 'register_screen.dart';

/// Login screen — supports Google, Apple, and email/password.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _loading = false;
  bool _obscure = true;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _signInWithGoogle() async {
    setState(() => _loading = true);
    try {
      await AuthService.signInWithGoogle();
    } catch (e) {
      _showError('Google Sign-In ล้มเหลว กรุณาลองใหม่');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signInWithApple() async {
    setState(() => _loading = true);
    try {
      await AuthService.signInWithApple();
    } catch (e) {
      _showError('Apple Sign-In ล้มเหลว กรุณาลองใหม่');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signInWithEmail() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _loading = true);
    try {
      await AuthService.signInWithEmail(_emailCtrl.text.trim(), _passCtrl.text);
    } on Exception catch (e) {
      final msg = e.toString().contains('wrong-password') ||
              e.toString().contains('user-not-found') ||
              e.toString().contains('invalid-credential')
          ? 'อีเมลหรือรหัสผ่านไม่ถูกต้อง'
          : 'เกิดข้อผิดพลาด กรุณาลองใหม่';
      _showError(msg);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red[700]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SizedBox(height: 24),

              // ── Logo / Title ─────────────────────────────────────────────
              const Icon(Icons.directions_run,
                  size: 64, color: Color(0xFF0070C0)),
              const SizedBox(height: 12),
              const Text('Vayu Run',
                  style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0070C0))),
              const SizedBox(height: 6),
              const Text('วิ่งเพื่อสุขภาพ ทำบุญด้วยกัน',
                  style: TextStyle(color: Colors.grey)),
              const SizedBox(height: 40),

              // ── Google ───────────────────────────────────────────────────
              _SocialButton(
                label: 'เข้าสู่ระบบด้วย Google',
                icon: Icons.g_mobiledata,
                color: Colors.white,
                textColor: Colors.black87,
                borderColor: Colors.grey[300],
                onPressed: _loading ? null : _signInWithGoogle,
              ),
              const SizedBox(height: 12),

              // ── Apple ────────────────────────────────────────────────────
              _SocialButton(
                label: 'เข้าสู่ระบบด้วย Apple',
                icon: Icons.apple,
                color: Colors.black,
                textColor: Colors.white,
                onPressed: _loading ? null : _signInWithApple,
              ),
              const SizedBox(height: 24),

              // ── Divider ──────────────────────────────────────────────────
              Row(children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child:
                      Text('หรือ', style: TextStyle(color: Colors.grey[500])),
                ),
                const Expanded(child: Divider()),
              ]),
              const SizedBox(height: 24),

              // ── Email form ───────────────────────────────────────────────
              Form(
                key: _formKey,
                child: Column(
                  children: [
                    TextFormField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: _inputDeco('อีเมล', Icons.email_outlined),
                      validator: (v) =>
                          (v == null || !v.contains('@')) ? 'อีเมลไม่ถูกต้อง' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _passCtrl,
                      obscureText: _obscure,
                      decoration: _inputDeco(
                        'รหัสผ่าน',
                        Icons.lock_outline,
                        suffix: GestureDetector(
                          onTap: () => setState(() => _obscure = !_obscure),
                          child: Icon(_obscure
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined),
                        ),
                      ),
                      validator: (v) =>
                          (v == null || v.length < 6) ? 'รหัสผ่านต้อง 6 ตัวขึ้นไป' : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: _loading ? null : _signInWithEmail,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0070C0),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: _loading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('เข้าสู่ระบบ',
                          style: TextStyle(fontSize: 16)),
                ),
              ),
              const SizedBox(height: 16),

              // ── Register link ────────────────────────────────────────────
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('ยังไม่มีบัญชี? '),
                  GestureDetector(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const RegisterScreen()),
                    ),
                    child: const Text(
                      'สมัครสมาชิก',
                      style: TextStyle(
                          color: Color(0xFF0070C0),
                          fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDeco(String label, IconData icon, {Widget? suffix}) =>
      InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        suffixIcon: suffix,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      );
}

// ── Shared social button widget ─────────────────────────────────────────────

class _SocialButton extends StatelessWidget {
  const _SocialButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.textColor,
    required this.onPressed,
    this.borderColor,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Color textColor;
  final Color? borderColor;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, color: textColor, size: 22),
        label: Text(label, style: TextStyle(color: textColor, fontSize: 15)),
        style: OutlinedButton.styleFrom(
          backgroundColor: color,
          side: BorderSide(color: borderColor ?? color),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
    );
  }
}
