// lib/run_screen.dart
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'run_repo.dart';

class RunScreen extends StatefulWidget {
  const RunScreen({super.key});

  @override
  State<RunScreen> createState() => _RunScreenState();
}

class _RunScreenState extends State<RunScreen> with WidgetsBindingObserver {
  // =========================
  // Runtime state
  // =========================
  bool _gpsReady = false;
  bool _isRunning = false;
  bool _isPaused = false;

  Duration _elapsed = Duration.zero;
  Timer? _ticker;

  StreamSubscription<Position>? _posSub;

  Position? _lastPos;
  Position? _currentPos;
  double _distanceMeters = 0.0;

  // Map
  GoogleMapController? _mapCtrl;
  final Set<Polyline> _polylines = {};
  final List<LatLng> _track = [];

  // DB points
  final List<Map<String, dynamic>> _pointsDb = []; // {lat, lon, ts}

  // UX tuning
  static const double _defaultZoom = 17;
  static const int _paceSmoothingWindow = 5;
  final List<double> _paceSamples = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initGps();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopTicker();
    _stopPositionStream();
    _mapCtrl?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Keep it simple for MVP: pause timer updates when app inactive
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _stopTicker();
    } else if (state == AppLifecycleState.resumed) {
      if (_isRunning && !_isPaused) _startTicker();
      _initGps();
    }
  }

  // =========================
  // GPS + Permission
  // =========================
  Future<void> _initGps() async {
    final ready = await _ensureLocationReady();
    if (!mounted) return;
    setState(() => _gpsReady = ready);

    if (ready) {
      // Pre-warm position for map center
      try {
        final pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.best,
          timeLimit: const Duration(seconds: 10),
        );
        _currentPos = pos;
        _moveMapTo(pos, animate: false);
        if (mounted) setState(() {});
      } catch (_) {
        // ignore
      }
    }
  }

  Future<bool> _ensureLocationReady() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return false;

    LocationPermission perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      return false;
    }
    return true;
  }

  // =========================
  // Run session control
  // =========================
  Future<void> _startOrResume() async {
    final ready = await _ensureLocationReady();
    if (!mounted) return;

    setState(() => _gpsReady = ready);
    if (!ready) {
      _toast('GPS not ready. Enable Location & permission.');
      return;
    }

    if (!_isRunning) {
      _resetSession(keepGps: true);
      setState(() {
        _isRunning = true;
        _isPaused = false;
      });
    } else {
      setState(() => _isPaused = false);
    }

    _startTicker();
    _startPositionStream();
  }

  void _pause() {
    if (!_isRunning) return;
    setState(() => _isPaused = true);
    _stopTicker();
    _stopPositionStream();
  }

  Future<void> _stopAndSave() async {
    if (!_isRunning) return;

    _stopTicker();
    _stopPositionStream();

    final summary = _buildSummary();

    setState(() {
      _isRunning = false;
      _isPaused = false;
    });

    // ---- Map summary -> RunRepo.saveRun schema ----
    final startAt = summary.startedAt;
    final endAt = summary.endedAt;
    final durationSec = summary.elapsed.inSeconds.clamp(0, 1 << 31);
    final distanceM = summary.distanceMeters;

    int avgPaceSecPerKm = 0;
    if (distanceM > 0) {
      final km = distanceM / 1000.0;
      avgPaceSecPerKm = (durationSec / km).round();
    }

    try {
      // ✅ SAVE to SQLite
      await RunRepo.saveRun(
        startAt: startAt,
        endAt: endAt,
        durationSec: durationSec,
        distanceM: distanceM,
        avgPaceSecPerKm: avgPaceSecPerKm,
        points: List<Map<String, dynamic>>.from(_pointsDb),
      );

      if (!mounted) return;

      // Confirm sheet
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => _SaveSheet(summary: summary),
      );

      // reset session UI
      _resetSession(keepGps: true);
      if (mounted) setState(() {});

      // ✅ Back to Home, trigger reload
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      _toast('Save failed: $e');
    }
  }

  void _resetSession({required bool keepGps}) {
    _elapsed = Duration.zero;
    _distanceMeters = 0;
    _lastPos = null;
    _track.clear();
    _polylines.clear();
    _paceSamples.clear();
    _pointsDb.clear();
    if (!keepGps) _gpsReady = false;
  }

  // =========================
  // Ticker
  // =========================
  void _startTicker() {
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_isRunning || _isPaused) return;
      setState(() => _elapsed += const Duration(seconds: 1));
    });
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  // =========================
  // GPS stream & track
  // =========================
  void _startPositionStream() {
    _posSub ??= Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 5,
      ),
    ).listen((pos) {
      if (!_isRunning || _isPaused) return;

      _currentPos = pos;
      _gpsReady = true;

      if (_lastPos != null) {
        final d = Geolocator.distanceBetween(
          _lastPos!.latitude,
          _lastPos!.longitude,
          pos.latitude,
          pos.longitude,
        );

        // Outlier guard: ignore huge jumps
        if (d >= 0.5 && d <= 50) {
          _distanceMeters += d;
          _appendTrack(pos);
        }
      } else {
        _appendTrack(pos);
      }

      _lastPos = pos;

      // Follow runner while running
      _moveMapTo(pos, animate: true);

      // Pace smoothing
      final pace = _paceMinPerKm();
      if (pace.isFinite && pace > 0) {
        _paceSamples.add(pace);
        if (_paceSamples.length > _paceSmoothingWindow) {
          _paceSamples.removeAt(0);
        }
      }

      if (mounted) setState(() {});
    }, onError: (_) {
      if (mounted) setState(() => _gpsReady = false);
    });
  }

  void _stopPositionStream() {
    _posSub?.cancel();
    _posSub = null;
  }

  void _appendTrack(Position pos) {
    final p = LatLng(pos.latitude, pos.longitude);
    _track.add(p);

    final ts = pos.timestamp.millisecondsSinceEpoch;
    _pointsDb.add({'lat': pos.latitude, 'lon': pos.longitude, 'ts': ts});

    _polylines
      ..clear()
      ..add(
        Polyline(
          polylineId: const PolylineId('run_track'),
          points: List.of(_track),
          width: 6,
        ),
      );
  }

  void _moveMapTo(Position pos, {required bool animate}) {
    final cam = CameraPosition(
      target: LatLng(pos.latitude, pos.longitude),
      zoom: _defaultZoom,
    );
    if (_mapCtrl == null) return;
    if (animate) {
      _mapCtrl!.animateCamera(CameraUpdate.newCameraPosition(cam));
    } else {
      _mapCtrl!.moveCamera(CameraUpdate.newCameraPosition(cam));
    }
  }

  // =========================
  // Computations
  // =========================
  double _distanceKm() => _distanceMeters / 1000.0;

  String _distanceText() {
    final km = _distanceKm();
    if (km < 0.1) return km.toStringAsFixed(2);
    if (km < 10) return km.toStringAsFixed(2);
    return km.toStringAsFixed(1);
  }

  double _paceMinPerKm() {
    final km = _distanceKm();
    if (km <= 0) return double.infinity;
    final minutes = _elapsed.inSeconds / 60.0;
    return minutes / km;
  }

  double _smoothedPace() {
    if (_paceSamples.isEmpty) return _paceMinPerKm();
    return _paceSamples.reduce((a, b) => a + b) / _paceSamples.length;
  }

  String _paceText() {
    final p = _smoothedPace();
    if (!p.isFinite || p <= 0) return '--:--';
    final totalSeconds = (p * 60).round();
    final mm = totalSeconds ~/ 60;
    final ss = totalSeconds % 60;
    return '${mm.toString().padLeft(2, '0')}:${ss.toString().padLeft(2, '0')}';
  }

  String _timeText() {
    final h = _elapsed.inHours;
    final m = _elapsed.inMinutes.remainder(60);
    final s = _elapsed.inSeconds.remainder(60);
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  RunSessionSummary _buildSummary() {
    return RunSessionSummary(
      startedAt: DateTime.now().subtract(_elapsed),
      endedAt: DateTime.now(),
      elapsed: _elapsed,
      distanceMeters: _distanceMeters,
      avgPaceMinPerKm: _paceMinPerKm().isFinite ? _paceMinPerKm() : 0,
      points: List.of(_track),
    );
  }

  // =========================
  // UI
  // =========================
  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.of(context).padding.bottom;
    final portrait = MediaQuery.of(context).orientation == Orientation.portrait;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Run', style: TextStyle(fontWeight: FontWeight.w800)),
        centerTitle: true,
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: Colors.black,
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _statusChips(),
            ),
            const SizedBox(height: 10),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: portrait ? _portraitMetrics() : _landscapeMetrics(),
            ),
            const SizedBox(height: 10),

            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: _buildMap(),
                ),
              ),
            ),

            Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, math.max(12, safeBottom + 12)),
              child: _bottomButtons(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusChips() {
    return Row(
      children: [
        Expanded(
          child: _chip(
            icon: Icons.gps_fixed,
            label: _gpsReady ? 'GPS Ready' : 'GPS Not Ready',
            tone: _gpsReady ? _ChipTone.good : _ChipTone.bad,
            onTap: _initGps,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _chip(
            icon: Icons.verified_user,
            label: 'PDPA-ready',
            tone: _ChipTone.neutral,
            onTap: () {},
          ),
        ),
      ],
    );
  }

  Widget _portraitMetrics() {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _metricCard(
                title: 'Distance',
                value: _distanceText(),
                unit: 'km',
                emphasize: _isRunning,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _metricCard(
                title: 'Pace',
                value: _paceText(),
                unit: 'min/km',
                emphasize: _isRunning,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _timeHeroCard(),
      ],
    );
  }

  Widget _landscapeMetrics() {
    return Row(
      children: [
        Expanded(
          child: _metricCard(title: 'Distance', value: _distanceText(), unit: 'km', emphasize: _isRunning),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _metricCard(title: 'Time', value: _timeText(), unit: '', emphasize: true),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _metricCard(title: 'Pace', value: _paceText(), unit: 'min/km', emphasize: _isRunning),
        ),
      ],
    );
  }

  Widget _timeHeroCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE7EAF0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Time',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Color(0xFF606B7A),
              ),
            ),
          ),
          Text(
            _timeText(),
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
              color: Colors.black,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMap() {
    final initial = _currentPos != null
        ? CameraPosition(
            target: LatLng(_currentPos!.latitude, _currentPos!.longitude),
            zoom: _defaultZoom,
          )
        : const CameraPosition(
            target: LatLng(13.7563, 100.5018), // Bangkok fallback
            zoom: 12,
          );

    return Stack(
      children: [
        GoogleMap(
          initialCameraPosition: initial,
          myLocationEnabled: true,
          myLocationButtonEnabled: false,
          compassEnabled: false,
          mapToolbarEnabled: false,
          zoomControlsEnabled: false,
          polylines: _polylines,
          onMapCreated: (c) => _mapCtrl = c,
        ),
        Positioned(
          right: 12,
          top: 12,
          child: _mapButton(
            icon: Icons.my_location,
            onPressed: () {
              if (_currentPos != null) {
                _moveMapTo(_currentPos!, animate: true);
              } else {
                _initGps();
              }
            },
          ),
        ),
      ],
    );
  }

  Widget _mapButton({required IconData icon, required VoidCallback onPressed}) {
    return Material(
      color: Colors.white,
      elevation: 2,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, color: Colors.black),
        ),
      ),
    );
  }

  Widget _bottomButtons() {
    final canStart = _gpsReady && (!_isRunning || _isPaused);
    final canPause = _isRunning && !_isPaused;
    final canStop = _isRunning;

    final leftLabel = canPause ? 'Pause' : (_isRunning ? 'Resume' : 'Start');
    final leftEnabled = canPause || canStart;

    return Row(
      children: [
        Expanded(
          child: _primaryButton(
            label: leftLabel,
            tone: _BtnTone.light,
            enabled: leftEnabled,
            onPressed: () {
              if (canPause) {
                _pause();
              } else {
                _startOrResume();
              }
            },
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _primaryButton(
            label: 'Stop & Save',
            tone: _BtnTone.dark,
            enabled: canStop,
            onPressed: _stopAndSave,
          ),
        ),
      ],
    );
  }

  Widget _metricCard({
    required String title,
    required String value,
    required String unit,
    required bool emphasize,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE7EAF0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w500,
              color: Color(0xFF606B7A),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: emphasize ? 26 : 24,
                      fontWeight: FontWeight.w500,
                      color: emphasize ? const Color(0xFF1E6BFF) : Colors.black,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  unit,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF7A8596),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip({
    required IconData icon,
    required String label,
    required _ChipTone tone,
    required VoidCallback onTap,
  }) {
    Color bg;
    Color fg;
    Color border;

    switch (tone) {
      case _ChipTone.good:
        bg = const Color(0xFFEAF2FF);
        fg = const Color(0xFF1E6BFF);
        border = const Color(0xFFD5E4FF);
        break;
      case _ChipTone.bad:
        bg = const Color(0xFFFFEDEE);
        fg = const Color(0xFFCC2D37);
        border = const Color(0xFFFFD2D6);
        break;
      case _ChipTone.neutral:
        bg = const Color(0xFFF1F4F9);
        fg = const Color(0xFF2F3A4A);
        border = const Color(0xFFE0E6F0);
        break;
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _primaryButton({
    required String label,
    required _BtnTone tone,
    required bool enabled,
    required VoidCallback onPressed,
  }) {
    final bg = tone == _BtnTone.dark ? const Color(0xFF111827) : Colors.white;
    final fg = tone == _BtnTone.dark ? Colors.white : Colors.black;
    final border = tone == _BtnTone.dark ? const Color(0xFF111827) : const Color(0xFFE7EAF0);

    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: SizedBox(
        height: 52,
        child: ElevatedButton(
          onPressed: enabled ? onPressed : null,
          style: ElevatedButton.styleFrom(
            elevation: 0,
            backgroundColor: bg,
            foregroundColor: fg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: border),
            ),
          ),
          child: Text(
            label,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
        ),
      ),
    );
  }
}

// =========================
// Internal UI model (NO conflict with repo RunSummary)
// =========================
class RunSessionSummary {
  final DateTime startedAt;
  final DateTime endedAt;
  final Duration elapsed;
  final double distanceMeters;
  final double avgPaceMinPerKm;
  final List<LatLng> points;

  RunSessionSummary({
    required this.startedAt,
    required this.endedAt,
    required this.elapsed,
    required this.distanceMeters,
    required this.avgPaceMinPerKm,
    required this.points,
  });
}

// =========================
// Save sheet
// =========================
class _SaveSheet extends StatelessWidget {
  const _SaveSheet({required this.summary});

  final RunSessionSummary summary;

  String _formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _formatDistance(double meters) {
    final km = meters / 1000.0;
    if (km < 10) return km.toStringAsFixed(2);
    return km.toStringAsFixed(1);
  }

  String _formatPace(double minPerKm) {
    if (!minPerKm.isFinite || minPerKm <= 0) return '--:--';
    final totalSeconds = (minPerKm * 60).round();
    final mm = totalSeconds ~/ 60;
    final ss = totalSeconds % 60;
    return '${mm.toString().padLeft(2, '0')}:${ss.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).padding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Saved', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          _row('Distance', '${_formatDistance(summary.distanceMeters)} km'),
          _row('Time', _formatDuration(summary.elapsed)),
          _row('Avg Pace', '${_formatPace(summary.avgPaceMinPerKm)} min/km'),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                elevation: 0,
                backgroundColor: const Color(0xFF111827),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              k,
              style: const TextStyle(
                color: Color(0xFF6B7280),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Text(v, style: const TextStyle(fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

enum _ChipTone { good, bad, neutral }
enum _BtnTone { light, dark }
