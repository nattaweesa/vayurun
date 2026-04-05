import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'run_repo.dart';

class RunDetailScreen extends StatefulWidget {
  final RunSummary summary;

  const RunDetailScreen({super.key, required this.summary});

  @override
  State<RunDetailScreen> createState() => _RunDetailScreenState();
}

class _RunDetailScreenState extends State<RunDetailScreen> {
  GoogleMapController? _map;
  late Future<List<LatLng>> _futureRoute;

  @override
  void initState() {
    super.initState();
    _futureRoute = _loadRoute();
  }

  Future<List<LatLng>> _loadRoute() async {
    final rows = await RunRepo.loadPoints(widget.summary.id);
    return rows
        .map((r) => LatLng(
              (r['lat'] as num).toDouble(),
              (r['lon'] as num).toDouble(),
            ))
        .toList();
  }

  LatLngBounds? _boundsOf(List<LatLng> pts) {
    if (pts.isEmpty) return null;

    double minLat = pts.first.latitude, maxLat = pts.first.latitude;
    double minLon = pts.first.longitude, maxLon = pts.first.longitude;

    for (final p in pts) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLon) minLon = p.longitude;
      if (p.longitude > maxLon) maxLon = p.longitude;
    }
    return LatLngBounds(
      southwest: LatLng(minLat, minLon),
      northeast: LatLng(maxLat, maxLon),
    );
  }

  String _fmtDurationSec(int sec) {
    final d = Duration(seconds: sec);
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  Future<void> _fitBoundsIfPossible(List<LatLng> pts) async {
    final b = _boundsOf(pts);
    if (b == null) return;

    const padding = 60.0;
    await Future.delayed(const Duration(milliseconds: 150));

    try {
      _map?.animateCamera(CameraUpdate.newLatLngBounds(b, padding));
    } catch (_) {
      final center = LatLng(
        (b.southwest.latitude + b.northeast.latitude) / 2,
        (b.southwest.longitude + b.northeast.longitude) / 2,
      );
      _map?.animateCamera(CameraUpdate.newLatLngZoom(center, 15));
    }
  }

  @override
  Widget build(BuildContext context) {
    const ktbBlue = Color(0xFF0070C0);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FB),
      appBar: AppBar(
        title: const Text('Run Detail'),
        backgroundColor: ktbBlue,
        foregroundColor: Colors.white,
      ),
      body: FutureBuilder<List<LatLng>>(
        future: _futureRoute,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(child: Text('Error: ${snap.error}'));
          }

          final pts = snap.data ?? <LatLng>[];
          final center = pts.isNotEmpty ? pts.first : const LatLng(13.7563, 100.5018);

          final markers = <Marker>{};
          if (pts.isNotEmpty) {
            markers.add(
              Marker(
                markerId: const MarkerId('start'),
                position: pts.first,
                infoWindow: const InfoWindow(title: 'Start'),
                icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
              ),
            );
            markers.add(
              Marker(
                markerId: const MarkerId('end'),
                position: pts.last,
                infoWindow: const InfoWindow(title: 'Finish'),
                icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
              ),
            );
          }

          final polylines = <Polyline>{};
          if (pts.length >= 2) {
            polylines.add(
              Polyline(
                polylineId: const PolylineId('route'),
                points: pts,
                width: 5,
                color: ktbBlue,
              ),
            );
          }

          return Column(
            children: [
              // Summary cards
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 16)],
                    border: Border.all(color: const Color(0xFFEAF1FB)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _miniMetric(
                          title: 'Distance',
                          value: widget.summary.distanceKm.toStringAsFixed(2),
                          unit: 'km',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _miniMetric(
                          title: 'Time',
                          value: _fmtDurationSec(widget.summary.durationSec),
                          unit: '',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _miniMetric(
                          title: 'Pace',
                          value: widget.summary.paceText,
                          unit: 'min/km',
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Map route (Google)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      color: Colors.white,
                      child: GoogleMap(
                        initialCameraPosition: CameraPosition(
                          target: center,
                          zoom: 15,
                        ),
                        onMapCreated: (c) {
                          _map = c;
                          if (pts.isNotEmpty) {
                            _fitBoundsIfPossible(pts);
                          }
                        },
                        myLocationEnabled: false,
                        myLocationButtonEnabled: false,
                        compassEnabled: true,
                        zoomControlsEnabled: false,
                        markers: markers,
                        polylines: polylines,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  // FIX: value/unit แยกบรรทัด + value กัน wrap/ellipsis
  Widget _miniMetric({
    required String title,
    required String value,
    required String unit,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 12, color: Colors.black54, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            softWrap: false,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        if (unit.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            unit,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: const TextStyle(fontSize: 11, color: Colors.black54, fontWeight: FontWeight.w700),
          ),
        ],
      ],
    );
  }
}
