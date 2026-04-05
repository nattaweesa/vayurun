import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:local_auth/local_auth.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// Current PDPA consent document version. Bump this string when the
/// privacy policy changes to force users to re-consent.
const kConsentVersion = '1.0';

class AuthService {
  AuthService._();

  static final _auth = FirebaseAuth.instance;
  static final _db = FirebaseFirestore.instance;
  static final _localAuth = LocalAuthentication();
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  // ── Current user ──────────────────────────────────────────────────────────

  static User? get currentUser => _auth.currentUser;
  static Stream<User?> get authStateChanges => _auth.authStateChanges();

  // ── Google Sign-In ────────────────────────────────────────────────────────

  static Future<UserCredential?> signInWithGoogle() async {
    final googleUser = await GoogleSignIn().signIn();
    if (googleUser == null) return null; // user cancelled

    final googleAuth = await googleUser.authentication;
    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );
    final result = await _auth.signInWithCredential(credential);
    await _ensureUserDoc(result.user!);
    return result;
  }

  // ── Apple Sign-In ─────────────────────────────────────────────────────────

  static Future<UserCredential?> signInWithApple() async {
    final appleCredential = await SignInWithApple.getAppleIDCredential(
      scopes: [
        AppleIDAuthorizationScopes.email,
        AppleIDAuthorizationScopes.fullName,
      ],
    );

    final oauthCredential = OAuthProvider('apple.com').credential(
      idToken: appleCredential.identityToken,
      accessToken: appleCredential.authorizationCode,
    );

    final result = await _auth.signInWithCredential(oauthCredential);
    await _ensureUserDoc(result.user!);
    return result;
  }

  // ── Email / Password ──────────────────────────────────────────────────────

  static Future<UserCredential> signInWithEmail(
      String email, String password) async {
    final result = await _auth.signInWithEmailAndPassword(
        email: email, password: password);
    await _ensureUserDoc(result.user!);
    return result;
  }

  static Future<UserCredential> registerWithEmail({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final result = await _auth.createUserWithEmailAndPassword(
        email: email, password: password);
    await result.user!.updateDisplayName(displayName);
    await result.user!.reload();
    await _ensureUserDoc(_auth.currentUser!);
    return result;
  }

  // ── PDPA Consent ──────────────────────────────────────────────────────────

  /// Returns true if the current user has accepted the latest consent version.
  static Future<bool> hasConsent() async {
    final user = currentUser;
    if (user == null) return false;
    final doc = await _db.collection('users').doc(user.uid).get();
    if (!doc.exists) return false;
    return doc.data()?['consentVersion'] == kConsentVersion;
  }

  /// Persist user's consent decision to Firestore.
  static Future<void> saveConsent({required bool marketingConsent}) async {
    final user = currentUser;
    if (user == null) return;
    await _db.collection('users').doc(user.uid).set({
      'consentVersion': kConsentVersion,
      'consentGrantedAt': FieldValue.serverTimestamp(),
      'marketingConsent': marketingConsent,
    }, SetOptions(merge: true));
  }

  // ── Face ID (local biometric gate) ────────────────────────────────────────

  static Future<bool> isBiometricAvailable() async {
    final canCheck = await _localAuth.canCheckBiometrics;
    if (!canCheck) return false;
    final biometrics = await _localAuth.getAvailableBiometrics();
    return biometrics.isNotEmpty;
  }

  static Future<bool> isFaceIdEnabled() async {
    final value = await _storage.read(key: 'face_id_enabled');
    return value == 'true';
  }

  static Future<void> setFaceIdEnabled(bool enabled) async {
    await _storage.write(key: 'face_id_enabled', value: enabled ? 'true' : 'false');
  }

  /// Show the biometric prompt and return whether it passed.
  static Future<bool> authenticateWithBiometrics() async {
    return _localAuth.authenticate(
      localizedReason: 'ยืนยันตัวตนเพื่อเข้า Vayu Run',
      options: const AuthenticationOptions(biometricOnly: true),
    );
  }

  // ── Sign Out ──────────────────────────────────────────────────────────────

  static Future<void> signOut() async {
    await GoogleSignIn().signOut();
    await _auth.signOut();
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  static Future<void> _ensureUserDoc(User user) async {
    final docRef = _db.collection('users').doc(user.uid);
    final doc = await docRef.get();
    if (!doc.exists) {
      final provider = user.providerData.isNotEmpty
          ? user.providerData.first.providerId
          : 'unknown';
      await docRef.set({
        'displayName': user.displayName ?? '',
        'email': user.email ?? '',
        'photoUrl': user.photoURL ?? '',
        'provider': provider,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
  }
}
