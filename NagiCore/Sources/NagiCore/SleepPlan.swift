import Foundation

/// A user's nightly intent. The smart window is expressed on each side of the
/// target wake time, so a value of 10 means a 20-minute monitoring session.
public struct SleepPlan: Codable, Equatable, Sendable {
  public static let supportedSleepMinutes = 240...720
  public static let supportedWindowMinutes = 5...15

  public var targetSleepMinutes: Int
  public var smartWindowMinutes: Int

  public init(
    targetSleepMinutes: Int = 420,
    smartWindowMinutes: Int = 10
  ) {
    self.targetSleepMinutes = targetSleepMinutes.clamped(to: Self.supportedSleepMinutes)
    self.smartWindowMinutes = smartWindowMinutes.clamped(to: Self.supportedWindowMinutes)
  }

  public static let recommended = SleepPlan()

  public func schedule(sleepOnset: Date) -> SmartWakeSchedule {
    let target = sleepOnset.addingTimeInterval(TimeInterval(targetSleepMinutes * 60))
    let window = TimeInterval(smartWindowMinutes * 60)
    return SmartWakeSchedule(
      sleepOnset: sleepOnset,
      targetWake: target,
      windowStart: target.addingTimeInterval(-window),
      windowEnd: target.addingTimeInterval(window)
    )
  }

  public func estimatedSchedule(
    sessionStartedAt: Date,
    estimatedSleepLatency: TimeInterval
  ) -> SmartWakeSchedule {
    schedule(sleepOnset: sessionStartedAt.addingTimeInterval(max(0, estimatedSleepLatency)))
  }
}

public struct SmartWakeSchedule: Codable, Equatable, Sendable {
  public let sleepOnset: Date
  public let targetWake: Date
  public let windowStart: Date
  public let windowEnd: Date

  public init(sleepOnset: Date, targetWake: Date, windowStart: Date, windowEnd: Date) {
    self.sleepOnset = sleepOnset
    self.targetWake = targetWake
    self.windowStart = windowStart
    self.windowEnd = windowEnd
  }

  public var monitoringDuration: TimeInterval {
    max(0, windowEnd.timeIntervalSince(windowStart))
  }
}

extension Comparable {
  fileprivate func clamped(to range: ClosedRange<Self>) -> Self {
    min(max(self, range.lowerBound), range.upperBound)
  }
}
