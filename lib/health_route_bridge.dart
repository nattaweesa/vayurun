import 'package:flutter/services.dart';

class HealthRouteBridge {
  static const MethodChannel _ch = MethodChannel('vayu_run/health_route');

  static Future<List<Map<String, dynamic>>> getWorkoutRoute({
    required int startAtMs,
    required int endAtMs,
  }) async {
    final res = await _ch.invokeMethod<List<dynamic>>('getWorkoutRoute', {
      'startAtMs': startAtMs,
      'endAtMs': endAtMs,
    });

    final list = (res ?? []).cast<Map>();
    return list
        .map((m) => {
              'lat': (m['lat'] as num).toDouble(),
              'lon': (m['lon'] as num).toDouble(),
              'ts': (m['ts'] as num).toInt(),
            })
        .toList();
  }

  /// Canonical workout summary from HealthKit (HKWorkout.totalDistance etc.)
  static Future<Map<String, dynamic>> getWorkoutSummary({
    required int startAtMs,
    required int endAtMs,
  }) async {
    final res = await _ch.invokeMethod<Map>('getWorkoutSummary', {
      'startAtMs': startAtMs,
      'endAtMs': endAtMs,
    });

    return (res ?? {}).cast<String, dynamic>();
  }
}
