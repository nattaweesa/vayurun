import 'package:flutter/material.dart';
import 'package:health/health.dart';
import 'health_route_bridge.dart';
import 'run_repo.dart';

class AppleHealthPocPage extends StatefulWidget {
  static const routeName = '/poc/apple-health';

  const AppleHealthPocPage({super.key});

  @override
  State<AppleHealthPocPage> createState() => _AppleHealthPocPageState();
}

class _AppleHealthPocPageState extends State<AppleHealthPocPage> {
  final Health _health = Health();

  bool _authorized = false;
  bool _loading = false;
  int _todaySteps = 0;
  DateTime? _lastSyncAt;
  String? _error;
  List<HealthDataPoint> _workouts = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _connectAndSync();
    });
  }

  Future<void> _connectAndSync() async {
    if (_loading) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final types = <HealthDataType>[
        HealthDataType.STEPS,
        HealthDataType.WORKOUT,
        // NOTE: เราไม่ต้อง sum distance แล้ว แต่ยังขอไว้ได้ เผื่อใช้ในอนาคต
        HealthDataType.DISTANCE_WALKING_RUNNING,
      ];

      final permissions = <HealthDataAccess>[
        HealthDataAccess.READ,
        HealthDataAccess.READ,
        HealthDataAccess.READ,
      ];

      final ok = await _health.requestAuthorization(
        types,
        permissions: permissions,
      );

      if (!ok) {
        setState(() {
          _authorized = false;
          _todaySteps = 0;
          _workouts = [];
          _lastSyncAt = null;
          _loading = false;
          _error = 'Health permission not granted. Please allow access in Settings.';
        });
        return;
      }

      final now = DateTime.now();
      final startToday = DateTime(now.year, now.month, now.day);
      final steps = await _health.getTotalStepsInInterval(startToday, now);

      // ดึง workout กว้างหน่อย (365 วัน) แล้วค่อย take(50)
      final startW = now.subtract(const Duration(days: 365));
      final workouts = await _health.getHealthDataFromTypes(
        types: [HealthDataType.WORKOUT],
        startTime: startW,
        endTime: now,
      );

      workouts.sort((a, b) => b.dateFrom.compareTo(a.dateFrom));

      setState(() {
        _authorized = true;
        _todaySteps = steps ?? 0;
        _workouts = workouts.take(50).toList();
        _lastSyncAt = DateTime.now();
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _authorized = false;
        _loading = false;
        _error = 'Error: $e';
      });
    }
  }

  String _fmt(DateTime? dt) {
    if (dt == null) return '-';
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  String _fmtDuration(Duration dur) {
    final mins = dur.inMinutes;
    final h = mins ~/ 60;
    final m = mins % 60;
    if (h <= 0) return '$m min';
    return '${h}h ${m}m';
  }

  String _fmtDistanceKm(double meters) {
    if (meters <= 0) return '--';
    return '${(meters / 1000.0).toStringAsFixed(2)} km';
  }

  Future<Map<String, dynamic>> _loadCanonicalSummary(HealthDataPoint w) async {
    // ดึง canonical summary จาก native: HKWorkout.totalDistance
    // NOTE: native จะเลือก workout ที่ startDate ใกล้ที่สุดใน window (±5 นาที)
    return HealthRouteBridge.getWorkoutSummary(
      startAtMs: w.dateFrom.millisecondsSinceEpoch,
      endAtMs: w.dateTo.millisecondsSinceEpoch,
    );
  }

  Future<void> _confirmAndImportWorkout(HealthDataPoint w) async {
    final dur = w.dateTo.difference(w.dateFrom);

    // Preview: ใช้ HKWorkout.totalDistance
    double previewDistanceM = 0;
    try {
      final summary = await _loadCanonicalSummary(w);
      previewDistanceM = (summary['totalDistanceM'] as num?)?.toDouble() ?? 0.0;
    } catch (_) {
      previewDistanceM = 0;
    }

    if (!mounted) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Import workout?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Type: ${w.typeString}'),
            const SizedBox(height: 6),
            Text('Start: ${_fmt(w.dateFrom)}'),
            Text('Duration: ${_fmtDuration(dur)}'),
            Text('Distance: ${_fmtDistanceKm(previewDistanceM)}'),
            const SizedBox(height: 10),
            const Text(
              'This will be saved to local History (runs) + route points (if available).',
              style: TextStyle(color: Colors.black54),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      // 1) canonical summary จาก HKWorkout
      final summary = await _loadCanonicalSummary(w);

      final distanceM = (summary['totalDistanceM'] as num?)?.toDouble() ?? 0.0;

      // optional: ใช้ start/end ของ workout ที่ native เลือกจริง (ลด mismatch)
      final startAtMs = (summary['startAtMs'] as num?)?.toInt();
      final endAtMs = (summary['endAtMs'] as num?)?.toInt();

      final startAt = (startAtMs != null)
          ? DateTime.fromMillisecondsSinceEpoch(startAtMs)
          : w.dateFrom;
      final endAt = (endAtMs != null)
          ? DateTime.fromMillisecondsSinceEpoch(endAtMs)
          : w.dateTo;

      // 2) save run summary
      final runId = await RunRepo.importFromAppleHealth(
        startAt: startAt,
        endAt: endAt,
        distanceM: distanceM,
      );

      // 3) fetch route points from native (may be empty)
      final routePts = await HealthRouteBridge.getWorkoutRoute(
        startAtMs: startAt.millisecondsSinceEpoch,
        endAtMs: endAt.millisecondsSinceEpoch,
      );

      // 4) save points
      await RunRepo.savePointsForRun(runId: runId, points: routePts);

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      setState(() {
        _error = 'Import error: $e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canImport = _authorized && !_loading;

    return Scaffold(
      appBar: AppBar(title: const Text('Apple Health Import')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton.icon(
              onPressed: _loading ? null : _connectAndSync,
              icon: const Icon(Icons.refresh),
              label: Text(_loading ? 'Syncing...' : 'Refresh'),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Status', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    _row('Authorized', _authorized ? 'Yes' : 'No'),
                    _row('Today Steps', '$_todaySteps'),
                    _row('Last Sync', _fmt(_lastSyncAt)),
                    const SizedBox(height: 6),
                    Text(
                      _authorized
                          ? 'Tip: Tap a workout below to import into History.'
                          : 'Tip: Enable Health permissions in iPhone Settings > Privacy & Security > Health > Vayu Run.',
                      style: const TextStyle(color: Colors.black54),
                    ),
                  ],
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
            const SizedBox(height: 16),
            const Text('Workouts (latest 50)', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Expanded(
              child: _workouts.isEmpty
                  ? Center(
                      child: Text(
                        _authorized ? 'No workouts found.' : 'No workouts found (or permission not granted).',
                      ),
                    )
                  : ListView.separated(
                      itemCount: _workouts.length,
                      separatorBuilder: (context, index) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final w = _workouts[i];
                        final dur = w.dateTo.difference(w.dateFrom);

                        return ListTile(
                          enabled: canImport,
                          leading: const Icon(Icons.directions_run),
                          title: Text(w.typeString),
                          subtitle: Text('${_fmt(w.dateFrom)} • ${_fmtDuration(dur)}'),
                          trailing: const Icon(Icons.download),
                          onTap: canImport ? () => _confirmAndImportWorkout(w) : null,
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(k)),
          Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
