import Foundation
import HealthKit

final class WatchHealthMonitor: @unchecked Sendable {
  private let store = HKHealthStore()
  private let stateLock = NSLock()
  private var query: HKAnchoredObjectQuery?
  private var callback: (@Sendable (Double) -> Void)?

  func requestAuthorization() async throws {
    guard HKHealthStore.isHealthDataAvailable(),
      let heartRate = HKObjectType.quantityType(forIdentifier: .heartRate)
    else { return }

    try await withCheckedThrowingContinuation {
      (continuation: CheckedContinuation<Void, any Error>) in
      store.requestAuthorization(toShare: [], read: [heartRate]) { success, error in
        if let error {
          continuation.resume(throwing: error)
        } else if success {
          continuation.resume(returning: ())
        } else {
          continuation.resume(returning: ())
        }
      }
    }
  }

  func start(onHeartRate: @escaping @Sendable (Double) -> Void) {
    guard let type = HKObjectType.quantityType(forIdentifier: .heartRate) else { return }
    let start = Date().addingTimeInterval(-30 * 60)
    let predicate = HKQuery.predicateForSamples(
      withStart: start, end: nil, options: .strictStartDate)

    let newQuery = HKAnchoredObjectQuery(
      type: type,
      predicate: predicate,
      anchor: nil,
      limit: HKObjectQueryNoLimit
    ) { [weak self] _, samples, _, _, _ in
      self?.emitLatest(samples)
    }
    newQuery.updateHandler = { [weak self] _, samples, _, _, _ in
      self?.emitLatest(samples)
    }

    stateLock.lock()
    guard query == nil else {
      stateLock.unlock()
      return
    }
    callback = onHeartRate
    query = newQuery
    stateLock.unlock()
    store.execute(newQuery)
  }

  func stop() {
    stateLock.lock()
    let activeQuery = query
    query = nil
    callback = nil
    stateLock.unlock()
    if let activeQuery { store.stop(activeQuery) }
  }

  private func emitLatest(_ samples: [HKSample]?) {
    guard let sample = (samples as? [HKQuantitySample])?.max(by: { $0.endDate < $1.endDate }) else {
      return
    }
    let unit = HKUnit.count().unitDivided(by: .minute())
    stateLock.lock()
    let callback = callback
    stateLock.unlock()
    callback?(sample.quantity.doubleValue(for: unit))
  }
}
