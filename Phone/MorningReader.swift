import Foundation
import HealthKit

/// Reads last night and today's resting pulse from Apple Health. Nothing is written, and nothing leaves the phone.
@MainActor
final class MorningReader {
    private let health = HKHealthStore()
    private let pulse = HKQuantityType(.restingHeartRate)
    private let nights = HKCategoryType(.sleepAnalysis)

    func read(now: Date = Date()) async -> Morning? {
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        // asks once; after that the system answers by itself
        try? await health.requestAuthorization(toShare: [], read: [pulse, nights])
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
