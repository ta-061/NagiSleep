import Foundation

/// The latest Smart Alarm state reported by the Watch counterpart.
///
/// This is intentionally separate from `WCSession.isReachable`. Reachability
/// only describes whether live messaging is possible at a particular moment;
/// a scheduled Smart Alarm remains valid after the apps stop being reachable.
public enum WatchAlarmStatus: String, Codable, Equatable, Sendable {
  case notScheduled
  case waitingForWatch
  case scheduled
  case monitoring
  case alerting
  case completed
  case failed

  public var isPrepared: Bool {
    switch self {
    case .scheduled, .monitoring, .alerting: true
    case .notScheduled, .waitingForWatch, .completed, .failed: false
    }
  }
}

public struct WatchSyncPayload: Codable, Equatable, Sendable {
  public let plan: SleepPlan
  public let activeSession: SleepSession?
  public let estimatedSleepLatency: TimeInterval
  public let planModifiedAt: Date?
  /// An explicit cancellation marker prevents an empty or delayed context
  /// from being mistaken for permission to discard a newer Watch session.
  public let cancelledSessionID: UUID?
  /// When this ID matches `activeSession.id`, the phone is asking the Watch to
  /// prepare Smart Alarm for that exact session. The request remains in the
  /// latest application context until the Watch acknowledges it.
  public let requestedSmartAlarmSessionID: UUID?
  public let sentAt: Date

  public init(
    plan: SleepPlan,
    activeSession: SleepSession?,
    estimatedSleepLatency: TimeInterval,
    planModifiedAt: Date? = nil,
    cancelledSessionID: UUID? = nil,
    requestedSmartAlarmSessionID: UUID? = nil,
    sentAt: Date = Date()
  ) {
    self.plan = plan
    self.activeSession = activeSession
    self.estimatedSleepLatency = estimatedSleepLatency
    self.planModifiedAt = planModifiedAt
    self.cancelledSessionID = cancelledSessionID
    self.requestedSmartAlarmSessionID = requestedSmartAlarmSessionID
    self.sentAt = sentAt
  }
}

public struct WatchEvent: Codable, Equatable, Sendable {
  public enum Kind: String, Codable, Sendable {
    case sessionStarted
    case sessionCancelled
    case alarmTriggered
    case sessionUpdated
    case sessionCompleted
    case planUpdated
    case smartAlarmPending
    case smartAlarmReady
    case smartAlarmFailed
    case motionOnsetEstimated
    case stateSnapshot
  }

  public let kind: Kind
  public let session: SleepSession?
  public let plan: SleepPlan?
  public let planModifiedAt: Date?
  public let alarmStatus: WatchAlarmStatus?
  /// A low-confidence, motion-only sleep-onset observation produced on Watch.
  /// The phone uses it only to improve estimates for future sessions.
  public let onsetObservation: MotionOnsetObservation?
  /// A diagnostic message for logs and recovery UI. It must never be required
  /// to reconstruct state because queued events may arrive much later.
  public let message: String?
  public let createdAt: Date

  public init(
    kind: Kind,
    session: SleepSession?,
    plan: SleepPlan? = nil,
    planModifiedAt: Date? = nil,
    alarmStatus: WatchAlarmStatus? = nil,
    onsetObservation: MotionOnsetObservation? = nil,
    message: String? = nil,
    createdAt: Date = Date()
  ) {
    self.kind = kind
    self.session = session
    self.plan = plan
    self.planModifiedAt = planModifiedAt
    self.alarmStatus = alarmStatus
    self.onsetObservation = onsetObservation
    self.message = message
    self.createdAt = createdAt
  }
}
