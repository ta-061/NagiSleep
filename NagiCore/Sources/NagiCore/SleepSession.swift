import Foundation

public struct SleepSession: Codable, Equatable, Identifiable, Sendable {
  public enum Status: String, Codable, Sendable {
    case scheduled
    case monitoring
    case alerting
    case completed
    case cancelled
  }

  public enum Origin: String, Codable, Sendable {
    case phone
    case watch
  }

  public let id: UUID
  public let startedAt: Date
  public var plan: SleepPlan
  public var estimatedSleepLatency: TimeInterval
  public var detectedSleepOnset: Date?
  public var schedule: SmartWakeSchedule
  public var status: Status
  public var origin: Origin
  public var endedAt: Date?

  public init(
    id: UUID = UUID(),
    startedAt: Date,
    plan: SleepPlan,
    estimatedSleepLatency: TimeInterval,
    detectedSleepOnset: Date? = nil,
    status: Status = .scheduled,
    origin: Origin
  ) {
    self.id = id
    self.startedAt = startedAt
    self.plan = plan
    self.estimatedSleepLatency = max(0, estimatedSleepLatency)
    self.detectedSleepOnset = detectedSleepOnset
    self.schedule = plan.estimatedSchedule(
      sessionStartedAt: startedAt,
      estimatedSleepLatency: estimatedSleepLatency
    )
    self.status = status
    self.origin = origin
  }

  public var effectiveSleepOnset: Date {
    detectedSleepOnset ?? schedule.sleepOnset
  }

  public var usesDetectedOnset: Bool {
    detectedSleepOnset != nil
  }

  /// Applies a HealthKit-confirmed sleep onset and moves every wake boundary
  /// together, preserving the exact requested sleep duration and window.
  public mutating func applyDetectedSleepOnset(_ onset: Date) {
    guard onset >= startedAt.addingTimeInterval(-5 * 60),
      onset <= startedAt.addingTimeInterval(2 * 60 * 60)
    else { return }
    detectedSleepOnset = onset
    schedule = plan.schedule(sleepOnset: onset)
  }

  public mutating func finish(at date: Date, cancelled: Bool = false) {
    endedAt = date
    status = cancelled ? .cancelled : .completed
  }
}
