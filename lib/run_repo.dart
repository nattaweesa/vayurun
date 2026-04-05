import 'package:firebase_auth/firebase_auth.dart';
import 'db.dart';
import 'services/firestore_run_service.dart';

class RunSummary {
  final int id;
  final String? firestoreId; // null when loaded from local SQLite only
  final DateTime startAt;
  final DateTime endAt;
  final int durationSec;
  final double distanceM;
  final int avgPaceSecPerKm;

  RunSummary({
    required this.id,
    this.firestoreId,
    required this.startAt,
    required this.endAt,
    required this.durationSec,
    required this.distanceM,
    required this.avgPaceSecPerKm,
  });

  double get distanceKm => distanceM / 1000.0;

  String get paceText {
    if (avgPaceSecPerKm <= 0) return '--';
    final m = avgPaceSecPerKm ~/ 60;
    final s = avgPaceSecPerKm % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}

class RunRepo {
  /// Returns true when the user is logged in to Firebase.
  static bool get _isLoggedIn =>
      FirebaseAuth.instance.currentUser != null;

  // ── Save run ────────────────────────────────────────────────────────────

  /// Save a GPS run. Uses Firestore when logged in, local SQLite otherwise.
  /// Returns an opaque int id for local UI compat.
  static Future<int> saveRun({
    required DateTime startAt,
    required DateTime endAt,
    required int durationSec,
    required double distanceM,
    required int avgPaceSecPerKm,
    required List<Map<String, dynamic>> points, // {lat, lon, ts}
    String source = 'gps',
  }) async {
    if (_isLoggedIn) {
      final id = await FirestoreRunService.saveRun(
        startAt: startAt,
        endAt: endAt,
        durationSec: durationSec,
        distanceM: distanceM,
        avgPaceSecPerKm: avgPaceSecPerKm,
        source: source,
      );
      return id.hashCode;
    }

    // Fallback: local SQLite (demo / offline mode)
    final db = await RunDb.instance();
    return db.transaction<int>((txn) async {
      final runId = await txn.insert('runs', {
        'start_at': startAt.millisecondsSinceEpoch,
        'end_at': endAt.millisecondsSinceEpoch,
        'duration_sec': durationSec,
        'distance_m': distanceM,
        'avg_pace_sec_per_km': avgPaceSecPerKm,
      });
      final batch = txn.batch();
      for (final pt in points) {
        batch.insert('points', {
          'run_id': runId,
          'lat': pt['lat'],
          'lon': pt['lon'],
          'ts': pt['ts'],
        });
      }
      await batch.commit(noResult: true);
      return runId;
    });
  }

  // ── Import from Apple Health ─────────────────────────────────────────────

  static Future<int> importFromAppleHealth({
    required DateTime startAt,
    required DateTime endAt,
    required double distanceM,
  }) async {
    final durationSec = endAt.difference(startAt).inSeconds.clamp(0, 1 << 31);
    int paceSecPerKm = 0;
    if (distanceM > 0) {
      final km = distanceM / 1000.0;
      paceSecPerKm = (durationSec / km).round();
    }
    return saveRun(
      startAt: startAt,
      endAt: endAt,
      durationSec: durationSec,
      distanceM: distanceM,
      avgPaceSecPerKm: paceSecPerKm,
      points: const [],
      source: 'apple_health',
    );
  }

  // ── List runs ─────────────────────────────────────────────────────────────

  static Future<List<RunSummary>> listRuns() async {
    if (_isLoggedIn) {
      return FirestoreRunService.listRuns();
    }

    // Fallback: local SQLite
    final db = await RunDb.instance();
    final rows = await db.query('runs', orderBy: 'start_at DESC');
    return rows.map((r) {
      return RunSummary(
        id: r['id'] as int,
        startAt: DateTime.fromMillisecondsSinceEpoch(r['start_at'] as int),
        endAt: DateTime.fromMillisecondsSinceEpoch(r['end_at'] as int),
        durationSec: r['duration_sec'] as int,
        distanceM: (r['distance_m'] as num).toDouble(),
        avgPaceSecPerKm: r['avg_pace_sec_per_km'] as int,
      );
    }).toList();
  }

  // ── GPS points (local only — not synced to Firestore in MVP2) ────────────

  static Future<void> savePointsForRun({
    required int runId,
    required List<Map<String, dynamic>> points,
  }) async {
    if (points.isEmpty || _isLoggedIn) return; // skip when using Firestore
    final db = await RunDb.instance();
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final pt in points) {
        batch.insert('points', {
          'run_id': runId,
          'lat': pt['lat'],
          'lon': pt['lon'],
          'ts': pt['ts'],
        });
      }
      await batch.commit(noResult: true);
    });
  }

  static Future<List<Map<String, dynamic>>> loadPoints(int runId) async {
    if (_isLoggedIn) return const []; // GPS points not stored in Firestore yet
    final db = await RunDb.instance();
    return db.query(
      'points',
      where: 'run_id = ?',
      whereArgs: [runId],
      orderBy: 'ts ASC',
    );
  }
}
