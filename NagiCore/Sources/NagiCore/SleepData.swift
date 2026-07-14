import Foundation

public enum SleepStage: String, Codable, CaseIterable, Sendable {
  case inBed
  case awake
  case core
  case deep
  case rem
  case asleepUnspecified

  public var isAsleep: Bool {
    switch self {
    case .core, .deep, .rem, .asleepUnspecified:
      true
    case .inBed, .awake:
      false
    }
  }
}

public struct SleepInterval: Codable, Equatable, Sendable {
  public let stage: SleepStage
  public let start: Date
  public let end: Date
  public let sourceIdentifier: String

  public init(stage: SleepStage, start: Date, end: Date, sourceIdentifier: String = "unknown") {
    self.stage = stage
    self.start = start
    self.end = end
    self.sourceIdentifier = sourceIdentifier
  }

  public var duration: TimeInterval {
    max(0, end.timeIntervalSince(start))
  }
}

public struct SleepNight: Codable, Equatable, Identifiable, Sendable {
  public let date: Date
  public let inBedStart: Date?
  public let sleepOnset: Date?
  public let wakeTime: Date?
  public let timeInBed: TimeInterval
  public let timeAsleep: TimeInterval
  public let awakeDuration: TimeInterval
  public let coreDuration: TimeInterval
  public let deepDuration: TimeInterval
  public let remDuration: TimeInterval

  public init(
    date: Date,
    inBedStart: Date?,
    sleepOnset: Date?,
    wakeTime: Date?,
    timeInBed: TimeInterval,
    timeAsleep: TimeInterval,
    awakeDuration: TimeInterval,
    coreDuration: TimeInterval,
    deepDuration: TimeInterval,
    remDuration: TimeInterval
  ) {
    self.date = date
    self.inBedStart = inBedStart
    self.sleepOnset = sleepOnset
    self.wakeTime = wakeTime
    self.timeInBed = max(0, timeInBed)
    self.timeAsleep = max(0, timeAsleep)
    self.awakeDuration = max(0, awakeDuration)
    self.coreDuration = max(0, coreDuration)
    self.deepDuration = max(0, deepDuration)
    self.remDuration = max(0, remDuration)
  }

  public var efficiency: Double? {
    guard timeInBed > 0 else { return nil }
    return min(1, timeAsleep / timeInBed)
  }

  /// The wake-day bucket is stable across HealthKit refreshes, avoiding list
  /// identity churn when the same night is rebuilt from source samples.
  public var id: Date { date }
}

public enum IntervalMath {
  /// Calculates the union rather than summing blindly, preventing duplicated
  /// HealthKit sources from inflating a night's sleep duration.
  public static func mergedDuration(of intervals: [SleepInterval]) -> TimeInterval {
    let sorted =
      intervals
      .filter { $0.end > $0.start }
      .sorted { $0.start < $1.start }
    guard var current = sorted.first else { return 0 }

    var total: TimeInterval = 0
    for interval in sorted.dropFirst() {
      if interval.start <= current.end {
        if interval.end > current.end {
          current = SleepInterval(
            stage: current.stage,
            start: current.start,
            end: interval.end,
            sourceIdentifier: current.sourceIdentifier
          )
        }
      } else {
        total += current.duration
        current = interval
      }
    }
    return total + current.duration
  }
}
