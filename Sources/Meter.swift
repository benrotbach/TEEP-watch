import Foundation
import HealthKit

/// Measures the workout: pulse and calories, through Apple's own workout recording.
/// While it runs, the watch keeps the app awake with the wrist down.
@MainActor
final class Meter: NSObject, ObservableObject {
    @Published private(set) var pulse = 0
    @Published private(set) var average = 0
    @Published private(set) var highest = 0
    @Published private(set) var calories = 0
    /// Meters since the start of a run.
    @Published private(set) var distance = 0.0
    /// The pulse over time, for the file that goes to Strava.
    private var trail: [(at: Date, hr: Int)] = []
    /// The iPhone is told that a workout began, so that it can show it on its locked screen.
    private var mirrored = false
    /// What went wrong, in short. The workout itself goes on without the measuring.
    @Published private(set) var problem: String?
    /// What the recording did so far, for the tests.
    @Published private(set) var trace = ""

    private let health = HKHealthStore()
    private let staged: Bool
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var busy = false

    init(screen: String?) {
        staged = screen != nil
        super.init()
        guard let screen, screen != "start", !screen.hasSuffix("flow") else { return }
        pulse = screen == "set" || screen == "runeasy" ? 118 : 132
        average = 121
        highest = 154
        calories = 236
    }

    /// Starts to measure, or goes on with a workout that was running when the app was closed.
    func start(running: Bool) async {
        guard !staged, session == nil, !busy else { return }
        busy = true
        defer { busy = false }
        guard HKHealthStore.isHealthDataAvailable() else { problem = "no health data"; return }
        do {
            if let running = try? await health.recoverActiveWorkoutSession() {
                let b = running.associatedWorkoutBuilder()
                // the data source does not come back with the workout
                b.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: running.workoutConfiguration)
                follow(running, b)
                trace += " recovered:\(running.state.rawValue)"
                if running.state == .running { mirror(running) }
                read(b)
                return
            }
            // a new workout starts from nothing, also after one that was given up
            pulse = 0; average = 0; highest = 0; calories = 0; distance = 0; trail = []
            try await HealthAsk.once(health)
            let kind = HKWorkoutConfiguration()
            kind.activityType = running ? .running : .traditionalStrengthTraining
            kind.locationType = running ? .outdoor : .indoor
            let s = try HKWorkoutSession(healthStore: health, configuration: kind)
            let b = s.associatedWorkoutBuilder()
            b.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: kind)
            follow(s, b)
            s.startActivity(with: Date())
            trace += " asked"
            try await b.beginCollection(at: Date())
            trace += " collecting"
            problem = nil
        } catch {
            session?.end()
            session = nil
            builder = nil
            problem = error.localizedDescription
        }
    }

    /// The pulse in whole seconds from `start`.
    func pulses(from start: Date) -> (at: [Int], hr: [Int])? {
        let l = trail.filter { $0.at >= start }
        return l.isEmpty ? nil : (l.map { Int($0.at.timeIntervalSince(start)) }, l.map(\.hr))
    }

    /// Opens the TEEP app on the iPhone in the background. Runs have no live screen there.
    private func mirror(_ s: HKWorkoutSession) {
        guard !mirrored, s.workoutConfiguration.activityType == .traditionalStrengthTraining else { return }
        mirrored = true
        Task {
            do { try await s.startMirroringToCompanionDevice(); trace += " mirrored" }
            catch { mirrored = false; trace += " no-mirror" }
        }
    }

    /// Stops, and keeps the workout in Apple Health unless `keep` is false.
    func stop(keep: Bool) async {
        guard let s = session, let b = builder else { return }
        session = nil
        builder = nil
        let now = Date()
        s.end()
        do {
            try await b.endCollection(at: now)
            if keep { _ = try await b.finishWorkout() } else { b.discardWorkout() }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func follow(_ s: HKWorkoutSession, _ b: HKLiveWorkoutBuilder) {
        session = s
        builder = b
        mirrored = false
        s.delegate = self
        b.delegate = self
    }

    private func read(_ b: HKLiveWorkoutBuilder) {
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        func whole(_ q: HKQuantity?, _ u: HKUnit) -> Int { Int((q?.doubleValue(for: u) ?? 0).rounded()) }
        if let h = b.statistics(for: HKQuantityType(.heartRate)) {
            pulse = whole(h.mostRecentQuantity(), perMinute)
            average = whole(h.averageQuantity(), perMinute)
            highest = whole(h.maximumQuantity(), perMinute)
            let at = h.mostRecentQuantityDateInterval()?.end ?? Date()
            if pulse > 0, trail.count < 4000, trail.last.map({ at.timeIntervalSince($0.at) >= 5 }) ?? true { trail.append((at, pulse)) }
        }
        if let e = b.statistics(for: HKQuantityType(.activeEnergyBurned)) {
            calories = whole(e.sumQuantity(), .kilocalorie())
        }
        if let d = b.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity() {
            distance = d.doubleValue(for: .meter())
        }
    }
}

extension Meter: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutSession(_ s: HKWorkoutSession, didChangeTo to: HKWorkoutSessionState, from: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in
            self.trace += " state:\(to.rawValue)"
            if to == .running { self.mirror(s) }
        }
    }
    nonisolated func workoutSession(_ s: HKWorkoutSession, didFailWithError error: Error) {
        let text = error.localizedDescription
        Task { @MainActor in self.problem = text }
    }
    nonisolated func workoutBuilderDidCollectEvent(_ b: HKLiveWorkoutBuilder) {}
    nonisolated func workoutBuilder(_ b: HKLiveWorkoutBuilder, didCollectDataOf types: Set<HKSampleType>) {
        let names = types.map { $0.identifier.replacingOccurrences(of: "HKQuantityTypeIdentifier", with: "") }.joined(separator: ",")
        Task { @MainActor in
            if self.pulse == 0 { self.trace += " got:" + names }
            self.read(b)
        }
    }
}
