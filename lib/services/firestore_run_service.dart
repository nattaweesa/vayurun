import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../run_repo.dart';

/// Firestore-backed run storage.
/// Mirrors the interface of RunRepo but persists data in Firestore under
/// users/{uid}/runs/{runId} so data is available across devices.
class FirestoreRunService {
  FirestoreRunService._();

  static final _db = FirebaseFirestore.instance;

  static String get _uid {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('FirestoreRunService: not authenticated');
    return uid;
  }

  static CollectionReference<Map<String, dynamic>> get _runsCol =>
      _db.collection('users').doc(_uid).collection('runs');

  // ── Write ─────────────────────────────────────────────────────────────────

  static Future<String> saveRun({
    required DateTime startAt,
    required DateTime endAt,
    required int durationSec,
    required double distanceM,
    required int avgPaceSecPerKm,
    String source = 'manual', // 'manual' | 'gps' | 'screenshot_ocr' | 'apple_health'
  }) async {
    final ref = await _runsCol.add({
      'startAt': Timestamp.fromDate(startAt),
      'endAt': Timestamp.fromDate(endAt),
      'durationSec': durationSec,
      'distanceM': distanceM,
      'avgPaceSecPerKm': avgPaceSecPerKm,
      'source': source,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  // ── Read ──────────────────────────────────────────────────────────────────

  static Future<List<RunSummary>> listRuns() async {
    final snap =
        await _runsCol.orderBy('startAt', descending: true).get();

    return snap.docs.map((doc) {
      final d = doc.data();
      return RunSummary(
        id: doc.id.hashCode, // int id kept for backward UI compat
        firestoreId: doc.id,
        startAt: (d['startAt'] as Timestamp).toDate(),
        endAt: (d['endAt'] as Timestamp).toDate(),
        durationSec: d['durationSec'] as int,
        distanceM: (d['distanceM'] as num).toDouble(),
        avgPaceSecPerKm: d['avgPaceSecPerKm'] as int,
      );
    }).toList();
  }

  // ── Delete ────────────────────────────────────────────────────────────────

  static Future<void> deleteRun(String firestoreId) async {
    await _runsCol.doc(firestoreId).delete();
  }

  // ── Campaign KM aggregation helper ────────────────────────────────────────

  /// Returns total km logged by the current user between [from] and [to].
  static Future<double> totalKmBetween(DateTime from, DateTime to) async {
    final snap = await _runsCol
        .where('startAt', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
        .where('startAt', isLessThanOrEqualTo: Timestamp.fromDate(to))
        .get();

    return snap.docs.fold<double>(
      0,
      (acc, doc) => acc + (doc.data()['distanceM'] as num).toDouble() / 1000,
    );
  }
}
