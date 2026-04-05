import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'apple_health_poc.dart';
import 'firebase_options.dart';
import 'home_screen.dart';
import 'screens/consent_screen.dart';
import 'screens/login_screen.dart';
import 'services/auth_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const VayuRunApp());
}

class VayuRunApp extends StatelessWidget {
  const VayuRunApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Vayu Run',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0070C0)),
        useMaterial3: true,
      ),
      home: const AuthGate(),
      routes: {
        AppleHealthPocPage.routeName: (_) => const AppleHealthPocPage(),
      },
    );
  }
}

/// Listens to Firebase auth state and routes to:
///  - LoginScreen     (not logged in)
///  - ConsentScreen   (logged in but no PDPA consent yet)
///  - BiometricGate   (logged in + consent, face ID enabled → prompt)
///  - HomeScreen      (fully authenticated + consented)
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  // null = pending, true = passed, false = blocked by face ID
  bool? _biometricPassed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkBiometric();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Re-prompt when app comes back from background
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkBiometric();
    }
  }

  Future<void> _checkBiometric() async {
    final user = AuthService.currentUser;
    if (user == null) {
      // Not logged in — biometric gate not needed
      if (mounted) setState(() => _biometricPassed = true);
      return;
    }
    final enabled = await AuthService.isFaceIdEnabled();
    if (!enabled) {
      if (mounted) setState(() => _biometricPassed = true);
      return;
    }
    final ok = await AuthService.authenticateWithBiometrics();
    if (mounted) setState(() => _biometricPassed = ok);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: AuthService.authStateChanges,
      builder: (context, authSnap) {
        if (authSnap.connectionState == ConnectionState.waiting ||
            _biometricPassed == null) {
          return const _LoadingScreen();
        }

        final user = authSnap.data;

        // Not logged in
        if (user == null) return const LoginScreen();

        // Biometric gate failed — show retry prompt
        if (_biometricPassed == false) {
          return _BiometricRetryScreen(onRetry: _checkBiometric);
        }

        // Check PDPA consent
        return FutureBuilder<bool>(
          future: AuthService.hasConsent(),
          builder: (context, consentSnap) {
            if (!consentSnap.hasData) return const _LoadingScreen();
            if (consentSnap.data == false) return const ConsentScreen();
            return const HomeScreen();
          },
        );
      },
    );
  }
}

// ── Supporting screens ───────────────────────────────────────────────────────

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Colors.white,
      body: Center(child: CircularProgressIndicator()),
    );
  }
}

class _BiometricRetryScreen extends StatelessWidget {
  const _BiometricRetryScreen({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.face_retouching_natural,
                size: 72, color: Colors.grey),
            const SizedBox(height: 16),
            const Text('ยืนยันตัวตนเพื่อเข้าใช้งาน',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500)),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.fingerprint),
              label: const Text('ลองอีกครั้ง'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0070C0),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () async => AuthService.signOut(),
              child: const Text('ออกจากระบบ',
                  style: TextStyle(color: Colors.grey)),
            ),
          ],
        ),
      ),
    );
  }
}
