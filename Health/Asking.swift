import Foundation
import HealthKit

/// One list for the iPhone and the watch. When each side asked for a list of its own, the permission window came back again and again.
enum HealthAsk {
    static let write: Set<HKSampleType> = [HKObjectType.workoutType()]
    static let read: Set<HKObjectType> = [
        HKObjectType.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.restingHeartRate),
        HKQuantityType(.activeEnergyBurned), HKQuantityType(.distanceWalkingRunning), HKCategoryType(.sleepAnalysis),
    ]

    /// Opens Apple's window only when Apple says that it is needed, and at most once in each version of the app.
    static func once(_ health: HKHealthStore, _ store: UserDefaults = .standard) async throws {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        guard store.string(forKey: "healthAsked") != version else { return }
        if try await health.statusForAuthorizationRequest(toShare: write, read: read) != .unnecessary {
            try await health.requestAuthorization(toShare: write, read: read)
        }
        store.set(version, forKey: "healthAsked")
    }
}
