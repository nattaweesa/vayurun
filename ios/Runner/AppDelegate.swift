import UIKit
import Flutter
import GoogleMaps
import HealthKit
import CoreLocation

@main
@objc class AppDelegate: FlutterAppDelegate {

  private let healthStore = HKHealthStore()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {

    GMSServices.provideAPIKey("AIzaSyAngOWGiNzGRISx-colS6_xtoUFOW-gqHY")

    GeneratedPluginRegistrant.register(with: self)

    // Scene-safe channel registration (no rootViewController needed)
    registerHealthChannel()

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // MARK: - Channel
  private func registerHealthChannel() {
    guard let registrar = self.registrar(forPlugin: "HealthRoutePlugin") else {
      NSLog("❌ HealthRoute: registrar not found")
      return
    }

    NSLog("✅ HealthRoute: channel registering via registrar")
    let channel = FlutterMethodChannel(
      name: "vayu_run/health_route",
      binaryMessenger: registrar.messenger()
    )

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      NSLog("✅ HealthRoute: received method = \(call.method)")

      guard let args = call.arguments as? [String: Any] else {
        result(FlutterError(code: "BAD_ARGS", message: "Missing arguments", details: nil))
        return
      }

      switch call.method {

      case "getWorkoutRoute":
        guard
          let startAtMs = args["startAtMs"] as? Int,
          let endAtMs = args["endAtMs"] as? Int
        else {
          result(FlutterError(code: "BAD_ARGS", message: "Missing startAtMs/endAtMs", details: nil))
          return
        }

        let start = Date(timeIntervalSince1970: TimeInterval(startAtMs) / 1000.0)
        let end = Date(timeIntervalSince1970: TimeInterval(endAtMs) / 1000.0)

        self.ensureHealthAuthorization { ok, err in
          if !ok {
            result(FlutterError(code: "ROUTE_ERROR", message: "Authorization failed: \(err ?? "unknown")", details: nil))
            return
          }

          self.getWorkoutRoutePoints(start: start, end: end) { points, errMsg in
            if let errMsg = errMsg {
              result(FlutterError(code: "ROUTE_ERROR", message: errMsg, details: nil))
            } else {
              result(points ?? [])
            }
          }
        }

      case "getWorkoutSummary":
        guard
          let startAtMs = args["startAtMs"] as? Int,
          let endAtMs = args["endAtMs"] as? Int
        else {
          result(FlutterError(code: "BAD_ARGS", message: "Missing startAtMs/endAtMs", details: nil))
          return
        }

        let start = Date(timeIntervalSince1970: TimeInterval(startAtMs) / 1000.0)
        let end = Date(timeIntervalSince1970: TimeInterval(endAtMs) / 1000.0)

        self.ensureHealthAuthorization { ok, err in
          if !ok {
            result(FlutterError(code: "SUMMARY_ERROR", message: "Authorization failed: \(err ?? "unknown")", details: nil))
            return
          }

          self.getWorkoutSummary(start: start, end: end) { summary, errMsg in
            if let errMsg = errMsg {
              result(FlutterError(code: "SUMMARY_ERROR", message: errMsg, details: nil))
            } else {
              result(summary ?? [:])
            }
          }
        }

      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  // MARK: - Authorization (fix "Authorization not determined")
  private func ensureHealthAuthorization(completion: @escaping (Bool, String?) -> Void) {
    guard HKHealthStore.isHealthDataAvailable() else {
      completion(false, "Health data is not available on this device.")
      return
    }

    let readTypes: Set<HKObjectType> = [
      HKObjectType.workoutType(),
      HKSeriesType.workoutRoute()
    ]

    healthStore.requestAuthorization(toShare: nil, read: readTypes) { success, error in
      if let error = error {
        completion(false, error.localizedDescription)
      } else {
        completion(success, success ? nil : "Health authorization denied.")
      }
    }
  }

  // MARK: - Workout selection helper (choose closest workout by startDate)
  private func findClosestWorkout(
    start: Date,
    end: Date,
    completion: @escaping (HKWorkout?, String?) -> Void
  ) {
    let workoutType = HKObjectType.workoutType()

    // Tolerance because stored workout timestamps may differ slightly
    let startTol = start.addingTimeInterval(-5 * 60)
    let endTol = end.addingTimeInterval(5 * 60)

    let pred = HKQuery.predicateForSamples(withStart: startTol, end: endTol, options: .strictStartDate)
    let sort = [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]

    let q = HKSampleQuery(sampleType: workoutType, predicate: pred, limit: 20, sortDescriptors: sort) { _, samples, error in
      if let error = error {
        completion(nil, "Workout query failed: \(error.localizedDescription)")
        return
      }

      let workouts = (samples as? [HKWorkout]) ?? []
      guard !workouts.isEmpty else {
        completion(nil, nil)
        return
      }

      // Choose closest startDate to requested start
      let chosen = workouts.min(by: { abs($0.startDate.timeIntervalSince(start)) < abs($1.startDate.timeIntervalSince(start)) })!
      completion(chosen, nil)
    }

    healthStore.execute(q)
  }

  // MARK: - Summary (canonical distance from HKWorkout.totalDistance)
  private func getWorkoutSummary(
    start: Date,
    end: Date,
    completion: @escaping ([String: Any]?, String?) -> Void
  ) {
    findClosestWorkout(start: start, end: end) { workout, err in
      if let err = err {
        completion(nil, err)
        return
      }
      guard let workout = workout else {
        completion([:], nil)
        return
      }

      let distanceM = workout.totalDistance?.doubleValue(for: HKUnit.meter()) ?? 0
      let durationSec = Int(workout.duration.rounded())
      let totalKcal = workout.totalEnergyBurned?.doubleValue(for: HKUnit.kilocalorie()) ?? 0

      completion([
        "startAtMs": Int(workout.startDate.timeIntervalSince1970 * 1000),
        "endAtMs": Int(workout.endDate.timeIntervalSince1970 * 1000),
        "durationSec": durationSec,
        "totalDistanceM": distanceM,
        "totalEnergyKcal": totalKcal
      ], nil)
    }
  }

  // MARK: - Route (HKWorkoutRoute -> [CLLocation] -> points)
  private func getWorkoutRoutePoints(
    start: Date,
    end: Date,
    completion: @escaping ([[String: Any]]?, String?) -> Void
  ) {
    findClosestWorkout(start: start, end: end) { [weak self] workout, err in
      guard let self = self else { return }

      if let err = err {
        completion(nil, err)
        return
      }
      guard let workout = workout else {
        completion([], nil)
        return
      }

      let routeType = HKSeriesType.workoutRoute()
      let predRoute = HKQuery.predicateForObjects(from: workout)

      let q2 = HKSampleQuery(sampleType: routeType, predicate: predRoute, limit: 1, sortDescriptors: nil) { [weak self] _, routeSamples, error in
        guard let self = self else { return }

        if let error = error {
          completion(nil, "Route query failed: \(error.localizedDescription)")
          return
        }

        guard let route = (routeSamples?.first as? HKWorkoutRoute) else {
          completion([], nil) // no route associated with this workout
          return
        }

        var out: [[String: Any]] = []

        let rq = HKWorkoutRouteQuery(route: route) { _, locationsOrNil, done, error in
          if let error = error {
            completion(nil, "Route locations failed: \(error.localizedDescription)")
            return
          }

          if let locs = locationsOrNil {
            for loc in locs {
              out.append([
                "lat": loc.coordinate.latitude,
                "lon": loc.coordinate.longitude,
                "ts": Int(loc.timestamp.timeIntervalSince1970 * 1000)
              ])
            }
          }

          if done {
            completion(out, nil)
          }
        }

        self.healthStore.execute(rq)
      }

      self.healthStore.execute(q2)
    }
  }
}
