import Foundation
import HealthKit
import NagiCore

final class HealthKitService: @unchecked Sendable {
  enum HealthError: LocalizedError {
    case unavailable
    case missingSleepType

    var errorDescription: String? {
      switch self {
      case .unavailable:
        String(localized: "error.health_unavailable")
      case .missingSleepType:
        String(localized: "error.health_type")
      }
    }
  }

  private let store = HKHealthStore()
  private var observerQuery: HKObserverQuery?

  var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

  func requestAuthorization() async throws {
    guard isAvailable else { throw HealthError.unavailable }
    let readTypes = requestedReadTypes()
    try await withCheckedThrowingContinuation {
      (continuation: CheckedContinuation<Void, any Error>) in
      store.requestAuthorization(toShare: [], read: readTypes) { success, error in
        if let error {
          continuation.resume(throwing: error)
        } else if success {
          continuation.resume(returning: ())
        } else {
          continuation.resume(throwing: HealthError.unavailable)
        }
      }
    }
  }

  func fetchRecentNights(days: Int = 30) async throws -> [SleepNight] {
    let calendar = Calendar.current
    let end = Date().addingTimeInterval(24 * 60 * 60)
    let start = calendar.date(byAdding: .day, value: -max(1, days), to: Date()) ?? Date.distantPast
    let intervals = try await fetchIntervals(from: start, to: end)
    return buildNights(from: intervals, calendar: calendar)
      .sorted { $0.date > $1.date }
  }

  func fetchIntervals(from start: Date, to end: Date = Date()) async throws -> [SleepInterval] {
    guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else {
      throw HealthError.missingSleepType
    }
    let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
    let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

    let samples: [HKCategorySample] = try await withCheckedThrowingContinuation { continuation in
      let query = HKSampleQuery(
        sampleType: type,
        predicate: predicate,
        limit: HKObjectQueryNoLimit,
        sortDescriptors: [sort]
      ) { _, samples, error in
        if let error {
          continuation.resume(throwing: error)
          return
        }
        continuation.resume(returning: samples as? [HKCategorySample] ?? [])
      }
      store.execute(query)
    }

    return samples.compactMap(Self.mapSample)
  }

  /// HealthKit background delivery is best-effort. The safety alarm remains
  /// scheduled from the personalized estimate until a real sample arrives.
  func startObservingSleepChanges(onChange: @escaping @Sendable () async -> Void) {
    guard observerQuery == nil,
      let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis)
    else { return }

    let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
      guard error == nil else {
        completion()
        return
      }
      let completion = HealthObserverCompletion(completion)
      Task {
        await onChange()
        completion.call()
      }
    }
    observerQuery = query
    store.execute(query)
    store.enableBackgroundDelivery(for: type, frequency: .immediate) { _, _ in }
  }

  private func requestedReadTypes() -> Set<HKObjectType> {
    var types: Set<HKObjectType> = []
    if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
      types.insert(sleep)
    }
    return types
  }

  private static func mapSample(_ sample: HKCategorySample) -> SleepInterval? {
    guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { return nil }
    let stage: SleepStage
    switch value {
    case .inBed: stage = .inBed
    case .awake: stage = .awake
    case .asleepCore: stage = .core
    case .asleepDeep: stage = .deep
    case .asleepREM: stage = .rem
    case .asleepUnspecified: stage = .asleepUnspecified
    default: return nil
    }
    return SleepInterval(
      stage: stage,
      start: sample.startDate,
      end: sample.endDate,
      sourceIdentifier: sample.sourceRevision.source.bundleIdentifier
    )
  }

  private func buildNights(from intervals: [SleepInterval], calendar: Calendar) -> [SleepNight] {
    let grouped = Dictionary(grouping: intervals) { interval in
      // Moving the date by noon keeps pre- and post-midnight sleep stages
      // together under the day on which the person wakes.
      calendar.startOfDay(for: interval.start.addingTimeInterval(12 * 60 * 60))
    }

    return grouped.compactMap { date, values in
      let asleep = values.filter(\.stage.isAsleep)
      guard let onset = asleep.map(\.start).min(),
        let wake = asleep.map(\.end).max(),
        wake > onset
      else { return nil }

      let inBed = values.filter { $0.stage == .inBed }
      let inBedStart = inBed.map(\.start).min()
      let timeAsleep = IntervalMath.mergedDuration(of: asleep)
      let measuredInBed = IntervalMath.mergedDuration(of: inBed)
      let timeInBed =
        measuredInBed > 0 ? measuredInBed : wake.timeIntervalSince(inBedStart ?? onset)

      return SleepNight(
        date: date,
        inBedStart: inBedStart,
        sleepOnset: onset,
        wakeTime: wake,
        timeInBed: timeInBed,
        timeAsleep: timeAsleep,
        awakeDuration: IntervalMath.mergedDuration(of: values.filter { $0.stage == .awake }),
        coreDuration: IntervalMath.mergedDuration(of: values.filter { $0.stage == .core }),
        deepDuration: IntervalMath.mergedDuration(of: values.filter { $0.stage == .deep }),
        remDuration: IntervalMath.mergedDuration(of: values.filter { $0.stage == .rem })
      )
    }
  }
}

/// HealthKit's observer completion closure predates Swift concurrency and
/// carries no Sendable annotation. The box preserves its one-shot lifetime
/// while the async refresh finishes.
private final class HealthObserverCompletion: @unchecked Sendable {
  private let action: () -> Void

  init(_ action: @escaping () -> Void) {
    self.action = action
  }

  func call() {
    action()
  }
}
