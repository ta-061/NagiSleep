import Foundation
import NagiCore
import Observation
@preconcurrency import WatchKit

enum WatchRuntimeState: Equatable {
  case idle
  case scheduled
  case monitoring
  case alerting
  case completed
  case failed(String)
}

@MainActor
@Observable
final class SmartAlarmRuntimeController: NSObject {
  static let shared = SmartAlarmRuntimeController()

  var state: WatchRuntimeState = .idle
  var lightSleepScore: Double = 0
  var latestMovement: Double = 0
  var latestHeartRate: Double?
  var onAlarmTriggered: ((SleepSession) -> Void)?
  var onSessionCompleted: ((SleepSession) -> Void)?
  var onSessionFailed: ((SleepSession, String) -> Void)?

  @ObservationIgnored private var runtimeSession: WKExtendedRuntimeSession?
  @ObservationIgnored private var currentSession: SleepSession?
  @ObservationIgnored private var analyzer: SmartWakeAnalyzer?
  @ObservationIgnored private let motion = WatchMotionMonitor()
  @ObservationIgnored private let health = WatchHealthMonitor()
  @ObservationIgnored private var monitorTask: Task<Void, Never>?
  @ObservationIgnored private var isMonitoringActive = false
  @ObservationIgnored private var didNotify = false
  @ObservationIgnored private let safetyCancellationLeadTime: TimeInterval = 5

  private override init() {
    super.init()
  }

  func configure(with session: SleepSession?) {
    currentSession = session
  }

  func requestMotionAuthorization() async throws {
    try await motion.requestAuthorization()
  }

  func schedule(for session: SleepSession) throws {
    let now = Date()
    guard session.schedule.windowEnd > now else {
      throw RuntimeError.wakeWindowPassed
    }
    guard session.schedule.windowStart.timeIntervalSince(now) < 36 * 60 * 60 else {
      throw RuntimeError.tooFarInAdvance
    }

    if let existing = runtimeSession, existing.state != .invalid {
      existing.invalidate()
    }

    stopMonitoring()
    currentSession = session
    didNotify = false
    lightSleepScore = 0
    latestMovement = 0
    latestHeartRate = nil
    analyzer = SmartWakeAnalyzer(schedule: session.schedule)

    let runtime = WKExtendedRuntimeSession()
    runtime.delegate = self
    runtimeSession = runtime
    let startDate = max(session.schedule.windowStart, now.addingTimeInterval(2))
    runtime.start(at: startDate)
    switch runtime.state {
    case .notStarted, .scheduled:
      state = .scheduled
    case .running:
      state = .monitoring
      startMonitoring()
    case .invalid:
      runtimeSession = nil
      state = .failed(String(localized: "watch.error_reservation_rejected"))
      throw RuntimeError.reservationRejected
    @unknown default:
      runtimeSession = nil
      state = .failed(String(localized: "watch.error_reservation_rejected"))
      throw RuntimeError.reservationRejected
    }
  }

  /// `start(at:)` reports some reservation failures asynchronously. Wait for
  /// the system session to leave `.notStarted` before the Watch reports that
  /// Smart Alarm is prepared. The phone keeps its independent fallback.
  func confirmReservation() async throws {
    for attempt in 0..<20 {
      guard let runtimeSession else { throw RuntimeError.reservationRejected }
      switch runtimeSession.state {
      case .scheduled:
        state = .scheduled
        return
      case .running:
        state = .monitoring
        startMonitoring()
        return
      case .invalid:
        throw RuntimeError.reservationRejected
      case .notStarted:
        if attempt < 19 {
          try await Task.sleep(for: .milliseconds(100))
        }
      @unknown default:
        throw RuntimeError.reservationRejected
      }
    }

    cancel()
    throw RuntimeError.reservationRejected
  }

  /// Called synchronously by the application delegate when watchOS relaunches
  /// Nagi for a previously scheduled smart-alarm session.
  func recover(_ runtime: WKExtendedRuntimeSession) {
    if currentSession == nil {
      currentSession = WatchLocalStore().load().activeSession
    }
    runtimeSession = runtime
    runtime.delegate = self
    guard let currentSession else {
      runtime.invalidate()
      runtimeSession = nil
      state = .idle
      return
    }
    analyzer = SmartWakeAnalyzer(schedule: currentSession.schedule)
    if runtime.state == .running {
      state = .monitoring
      startMonitoring()
    } else {
      state = .scheduled
    }
  }

  func acknowledgeAlarm() {
    guard state == .alerting else { return }
    runtimeSession?.invalidate()
    state = .completed
    if let currentSession { onSessionCompleted?(currentSession) }
  }

  func cancel() {
    runtimeSession?.invalidate()
    stopMonitoring()
    runtimeSession = nil
    analyzer = nil
    didNotify = false
    state = .idle
  }

  private func startMonitoring() {
    guard !isMonitoringActive else { return }
    guard let currentSession else {
      state = .failed(String(localized: "watch.error_missing_session"))
      runtimeSession?.invalidate()
      return
    }
    isMonitoringActive = true
    analyzer = SmartWakeAnalyzer(schedule: currentSession.schedule)
    motion.start { [weak self] movement in
      Task { @MainActor in self?.latestMovement = movement }
    }
    health.start { [weak self] bpm in
      Task { @MainActor in self?.latestHeartRate = bpm }
    }
    monitorTask?.cancel()
    monitorTask = Task { @MainActor [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled else { return }
        self?.evaluateCurrentMoment()
      }
    }
  }

  private func evaluateCurrentMoment() {
    guard !didNotify, var analyzer else { return }
    let now = Date()
    if let windowEnd = currentSession?.schedule.windowEnd,
      now >= windowEnd.addingTimeInterval(-safetyCancellationLeadTime)
    {
      lightSleepScore = 1
      triggerAlarm()
      return
    }
    let decision = analyzer.observe(
      SensorSnapshot(
        timestamp: now,
        movement: latestMovement,
        heartRate: latestHeartRate
      )
    )
    self.analyzer = analyzer
    lightSleepScore = decision.lightSleepScore
    if decision.phase == .wake {
      triggerAlarm()
    }
  }

  private func triggerAlarm() {
    guard !didNotify,
      let runtimeSession,
      runtimeSession.state == .running,
      var currentSession
    else { return }
    didNotify = true
    currentSession.status = .alerting
    self.currentSession = currentSession
    state = .alerting
    stopMonitoring()
    runtimeSession.notifyUser(hapticType: .notification, repeatHandler: nil)
    onAlarmTriggered?(currentSession)
  }

  private func stopMonitoring() {
    monitorTask?.cancel()
    monitorTask = nil
    motion.stop()
    health.stop()
    isMonitoringActive = false
  }

  private func runtimeDidStart(id: ObjectIdentifier) {
    guard runtimeSession.map(ObjectIdentifier.init) == id else { return }
    guard state != .monitoring else { return }
    state = .monitoring
    startMonitoring()
  }

  private func runtimeWillExpire(id: ObjectIdentifier) {
    guard runtimeSession.map(ObjectIdentifier.init) == id else { return }
    if !didNotify { triggerAlarm() }
  }

  private func runtimeDidInvalidate(
    id: ObjectIdentifier,
    normal: Bool,
    errorMessage: String?
  ) {
    guard runtimeSession.map(ObjectIdentifier.init) == id else { return }
    runtimeSession = nil
    stopMonitoring()
    if state == .completed {
      return
    } else if didNotify {
      state = .completed
      if let currentSession { onSessionCompleted?(currentSession) }
    } else if normal {
      state = .idle
    } else {
      let message = errorMessage ?? String(localized: "watch.error_runtime")
      state = .failed(message)
      if let currentSession { onSessionFailed?(currentSession, message) }
    }
  }
}

extension SmartAlarmRuntimeController: WKExtendedRuntimeSessionDelegate {
  nonisolated func extendedRuntimeSessionDidStart(
    _ extendedRuntimeSession: WKExtendedRuntimeSession
  ) {
    let id = ObjectIdentifier(extendedRuntimeSession)
    Task { @MainActor [weak self] in self?.runtimeDidStart(id: id) }
  }

  nonisolated func extendedRuntimeSessionWillExpire(
    _ extendedRuntimeSession: WKExtendedRuntimeSession
  ) {
    let id = ObjectIdentifier(extendedRuntimeSession)
    Task { @MainActor [weak self] in self?.runtimeWillExpire(id: id) }
  }

  nonisolated func extendedRuntimeSession(
    _ extendedRuntimeSession: WKExtendedRuntimeSession,
    didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
    error: (any Error)?
  ) {
    let id = ObjectIdentifier(extendedRuntimeSession)
    let normal = reason == .none
    let message = error?.localizedDescription
    Task { @MainActor [weak self] in
      self?.runtimeDidInvalidate(id: id, normal: normal, errorMessage: message)
    }
  }
}

private enum RuntimeError: LocalizedError {
  case wakeWindowPassed
  case tooFarInAdvance
  case reservationRejected

  var errorDescription: String? {
    switch self {
    case .wakeWindowPassed: String(localized: "watch.error_window_passed")
    case .tooFarInAdvance: String(localized: "watch.error_too_far")
    case .reservationRejected: String(localized: "watch.error_reservation_rejected")
    }
  }
}
