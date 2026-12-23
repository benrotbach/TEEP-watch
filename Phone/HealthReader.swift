import Foundation
import HealthKit

/// Reads last night, today's resting pulse and the runs of the last twelve weeks from Apple Health. Nothing is written, and nothing leaves the phone.
@MainActor
final class HealthReader {
    private let health = HKHealthStore()
    private let pulse = HKQuantityType(.restingHeartRate)
    private let nights = HKCategoryType(.sleepAnalysis)

    private let beat = HKQuantityType(.heartRate)
    private let way = HKQuantityType(.distanceWalkingRunning)

    /// Asks once, for everything together; after that the system answers by itself.
    func ask() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        try? await health.requestAuthorization(toShare: [], read: [pulse, nights, beat, way, HKObjectType.workoutType()])
        return true
    }

    func runs(now: Date = Date()) async -> HealthRuns {
        let from = Calendar.current.startOfDay(for: now).addingTimeInterval(-84 * 86_400)
        let when = HKQuery.predicateForSamples(withStart: from, end: now, options: .strictStartDate)
        let all = NSCompoundPredicate(andPredicateWithSubpredicates: [when, HKQuery.predicateForWorkouts(with: .running)])
        let q = HKSampleQueryDescriptor(predicates: [.workout(all)], sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 200)
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        let found = ((try? await q.result(for: health)) ?? []).compactMap { w -> HealthRun? in
            if HealthRun.ours(w.sourceRevision.source.bundleIdentifier) { return nil }
            let meters = w.statistics(for: way)?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
            let s = w.statistics(for: beat)
            return HealthRun(id: w.uuid, start: w.startDate, meters: meters, seconds: w.duration,
                             pulse: s?.averageQuantity()?.doubleValue(for: perMinute), top: s?.maximumQuantity()?.doubleValue(for: perMinute))
        }
        return HealthRuns(runs: found)
    }

    func read(now: Date = Date()) async -> Morning? {
        let today = Calendar.current.startOfDay(for: now)

        let beats = HKSampleQueryDescriptor(predicates: [.quantitySample(type: pulse, predicate: HKQuery.predicateForSamples(withStart: today, end: now, options: .strictStartDate))],
                                            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        let rhr = (try? await beats.result(for: health))?.first?.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))

        // from six in the evening to two in the afternoon
        let from = today.addingTimeInterval(-6 * 3600), to = min(now, today.addingTimeInterval(14 * 3600))
        let sleep = HKSampleQueryDescriptor(predicates: [.categorySample(type: nights, predicate: HKQuery.predicateForSamples(withStart: from, end: to, options: .strictStartDate))],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        let parts = ((try? await sleep.result(for: health)) ?? []).filter { asleep.contains($0.value) }.map { DateInterval(start: $0.startDate, end: $0.endDate) }
        return Morning(day: dayText(now), rhr: rhr, asleep: Morning.union(parts))
    }
}
