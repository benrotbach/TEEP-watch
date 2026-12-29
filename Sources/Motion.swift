import CoreMotion
import Foundation

/// The movement of the wrist during one set, only in the memory of the watch.
final class Motion: @unchecked Sendable {
    private let sensor = CMMotionManager()
    private let line: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 1; return q }()
    private let lock = NSLock()
    private var kept: [[Double]] = []
    /// Two minutes. Of a longer wait only its end is kept, where the set is.
    private let most = Int(RepCount.hz) * 120

    /// A new set: what was before it is forgotten.
    func start() {
        lock.withLock { kept = [] }
        guard sensor.isDeviceMotionAvailable, !sensor.isDeviceMotionActive else { return }
        sensor.deviceMotionUpdateInterval = 1 / RepCount.hz
        sensor.startDeviceMotionUpdates(to: line) { [weak self] m, _ in
            guard let self, let m else { return }
            let g = m.gravity, a = m.userAcceleration
            self.lock.withLock {
                self.kept.append([g.x, g.y, g.z, a.x, a.y, a.z])
                if self.kept.count > self.most + 500 { self.kept.removeFirst(500) }
            }
        }
    }

    func stop() { if sensor.isDeviceMotionActive { sensor.stopDeviceMotionUpdates() } }

    /// What moved since the start, and an empty page for the next set.
    func take() -> (g: [[Double]], a: [[Double]])? {
        let l = lock.withLock { let l = kept; kept = []; return l }.suffix(most)
        guard l.count > Int(RepCount.hz) * 3 else { return nil }
        let c = (0..<6).map { k in l.map { $0[k] } }
        return (Array(c[0..<3]), Array(c[3..<6]))
    }
}
