import CoreMotion
import Foundation

final class WatchMotionMonitor: @unchecked Sendable {
  private let manager = CMMotionManager()
  private let activityManager = CMMotionActivityManager()
  private let queue: OperationQueue = {
    let queue = OperationQueue()
    queue.name = "app.nagi.smart-wake-motion"
    queue.qualityOfService = .utility
    queue.maxConcurrentOperationCount = 1
    return queue
  }()
  private var magnitudes: [Double] = []
  private var lastEmission = Date.distantPast

  func requestAuthorization() async throws {
    guard CMMotionActivityManager.isActivityAvailable() else { return }
    switch CMMotionActivityManager.authorizationStatus() {
    case .authorized: return
    case .denied, .restricted: throw WatchMotionError.denied
    case .notDetermined:
      break
    @unknown default:
      break
    }

    try await withCheckedThrowingContinuation {
      (continuation: CheckedContinuation<Void, any Error>) in
      let end = Date()
      activityManager.queryActivityStarting(
        from: end.addingTimeInterval(-60),
        to: end,
        to: queue
      ) { _, error in
        switch CMMotionActivityManager.authorizationStatus() {
        case .denied, .restricted:
          continuation.resume(throwing: WatchMotionError.denied)
        default:
          if let error {
            continuation.resume(throwing: error)
          } else {
            continuation.resume(returning: ())
          }
        }
      }
    }
  }

  func start(onMovement: @escaping @Sendable (Double) -> Void) {
    guard manager.isDeviceMotionAvailable else {
      onMovement(0)
      return
    }
    manager.deviceMotionUpdateInterval = 0.2
    manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
      guard let self, let acceleration = motion?.userAcceleration else { return }
      let magnitude = sqrt(
        acceleration.x * acceleration.x + acceleration.y * acceleration.y + acceleration.z
          * acceleration.z
      )
      self.magnitudes.append(magnitude)
      if self.magnitudes.count > 25 { self.magnitudes.removeFirst() }

      let now = Date()
      guard now.timeIntervalSince(self.lastEmission) >= 1 else { return }
      self.lastEmission = now
      let rms = sqrt(
        self.magnitudes.reduce(0) { $0 + $1 * $1 } / Double(max(1, self.magnitudes.count)))
      onMovement(min(1, rms / 0.18))
    }
  }

  func stop() {
    manager.stopDeviceMotionUpdates()
    queue.addOperation { [weak self] in
      self?.magnitudes.removeAll(keepingCapacity: true)
      self?.lastEmission = .distantPast
    }
  }
}

private enum WatchMotionError: LocalizedError {
  case denied

  var errorDescription: String? {
    String(localized: "watch.error_motion_denied")
  }
}
