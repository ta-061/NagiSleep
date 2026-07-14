import Foundation
import NagiCore
import Observation
import WatchKit

@MainActor
@Observable
final class WatchSessionModel {
  var plan: SleepPlan
  var activeSession: SleepSession?
  var estimatedSleepLatency: TimeInterval
  var watchAlarmStatus: WatchAlarmStatus
  var batteryLevel: Double?
  var isStarting = false
  var presentedError: String?

  let runtime = SmartAlarmRuntimeController.shared
  let connectivity: WatchConnectivityService

  @ObservationIgnored private let localStore: WatchLocalStore
  @ObservationIgnored private let health: WatchHealthMonitor
  @ObservationIgnored private let safetyAlarm: WatchSafetyAlarm
  @ObservationIgnored private let onsetRecorder: WatchSleepOnsetRecorder
  @ObservationIgnored private var didBootstrap = false
  @ObservationIgnored private var pendingSessionCorrection: SleepSession?
  @ObservationIgnored private var lastPhonePayloadAt: Date?
  @ObservationIgnored private var planModifiedAt: Date?
  @ObservationIgnored private var preparedSmartAlarmSessionID: UUID?
  @ObservationIgnored private var pendingSmartAlarmSessionID: UUID?
  @ObservationIgnored private var adoptedPhoneSessionID: UUID?
  @ObservationIgnored private var pendingActivationTask: Task<Void, Never>?
  @ObservationIgnored private var motionRecordingState: WatchMotionRecordingState?
  @ObservationIgnored private var motionOnsetObservations: [MotionOnsetObservation]
  @ObservationIgnored private var isProcessingMotionRecording = false

  init(
    localStore: WatchLocalStore = WatchLocalStore(),
    health: WatchHealthMonitor = WatchHealthMonitor(),
    safetyAlarm: WatchSafetyAlarm = WatchSafetyAlarm(),
    onsetRecorder: WatchSleepOnsetRecorder = WatchSleepOnsetRecorder(),
    connectivity: WatchConnectivityService = WatchConnectivityService()
  ) {
    self.localStore = localStore
    self.health = health
    self.safetyAlarm = safetyAlarm
    self.onsetRecorder = onsetRecorder
    self.connectivity = connectivity

    let persisted = localStore.load()
    plan = persisted.plan
    activeSession = persisted.activeSession
    pendingSessionCorrection = persisted.pendingSessionCorrection
    estimatedSleepLatency = persisted.estimatedSleepLatency
    batteryLevel = nil
    lastPhonePayloadAt = persisted.lastPhonePayloadAt
    planModifiedAt = persisted.planModifiedAt
    preparedSmartAlarmSessionID = persisted.preparedSmartAlarmSessionID
    pendingSmartAlarmSessionID = persisted.pendingSmartAlarmSessionID
    adoptedPhoneSessionID = persisted.adoptedPhoneSessionID
    motionRecordingState = persisted.motionRecordingState
    motionOnsetObservations = persisted.motionOnsetObservations ?? []
    if let activeID = persisted.activeSession?.id,
      persisted.preparedSmartAlarmSessionID == activeID
    {
      watchAlarmStatus = .scheduled
    } else if let activeID = persisted.activeSession?.id,
      persisted.pendingSmartAlarmSessionID == activeID
    {
      watchAlarmStatus = .waitingForWatch
    } else {
      watchAlarmStatus = .notScheduled
    }
    runtime.configure(with: persisted.activeSession)

    connectivity.onPayload = { [weak self] payload in
      self?.apply(payload)
    }
    connectivity.onActivated = { [weak self] in
      self?.sendStateSnapshot()
    }
    runtime.onAlarmTriggered = { [weak self] session in
      self?.alarmDidTrigger(session)
    }
    runtime.onSessionCompleted = { [weak self] session in
      self?.alarmDidComplete(session)
    }
    runtime.onSessionFailed = { [weak self] session, message in
      self?.runtimeDidFail(session, message: message)
    }
  }

  var proposedSchedule: SmartWakeSchedule {
    plan.estimatedSchedule(
      sessionStartedAt: Date(),
      estimatedSleepLatency: estimatedSleepLatency
    )
  }

  var isBatteryLow: Bool {
    batteryLevel.map { $0 < 0.30 } ?? false
  }

  var batteryText: String? {
    guard let batteryLevel else { return nil }
    return String(
      format: String(localized: "watch.battery_level"),
      Int((batteryLevel * 100).rounded())
    )
  }

  var isWatchAlarmPrepared: Bool {
    guard let activeSession else { return false }
    return preparedSmartAlarmSessionID == activeSession.id && watchAlarmStatus.isPrepared
  }

  var needsWatchActivation: Bool {
    guard let activeSession,
      activeSession.schedule.windowEnd > Date()
    else {
      return false
    }
    switch runtime.state {
    case .idle, .completed, .failed: return true
    case .scheduled, .monitoring, .alerting: return false
    }
  }

  var phoneConnectionText: String {
    switch connectivity.connectionState {
    case .unsupported: String(localized: "watch.connection.unsupported")
    case .activating: String(localized: "watch.connection.checking")
    case .companionNotInstalled: String(localized: "watch.connection.phone_missing")
    case .available: String(localized: "watch.connection.available")
    case .reachable: String(localized: "watch.connection.syncing")
    case .failed: String(localized: "watch.connection.failed")
    }
  }

  func bootstrap() {
    guard !didBootstrap else { return }
    didBootstrap = true
    refreshBatteryLevel()
    if let activeSession, activeSession.schedule.windowEnd <= Date() {
      runtime.cancel()
      self.activeSession = nil
      pendingSessionCorrection = nil
      preparedSmartAlarmSessionID = nil
      pendingSmartAlarmSessionID = nil
      adoptedPhoneSessionID = nil
      watchAlarmStatus = .completed
      persist()
      Task { await safetyAlarm.cancel(id: activeSession.id) }
    }
    connectivity.activate()
    activatePendingSmartAlarmIfNeeded()
    Task { await processMotionRecordingIfNeeded() }
  }

  func applicationDidBecomeActive() {
    refreshBatteryLevel()
    applyPendingScheduleCorrection()
    activatePendingSmartAlarmIfNeeded()
    Task { await processMotionRecordingIfNeeded() }
  }

  func startOrActivateSession() async {
    guard !isStarting else { return }
    if let activeSession, preparedSmartAlarmSessionID == activeSession.id {
      switch runtime.state {
      case .scheduled, .monitoring, .alerting:
        watchAlarmStatus = alarmStatus(for: runtime.state)
        beginMotionRecordingIfNeeded(for: activeSession)
        sendSmartAlarmReady(activeSession)
        return
      case .idle, .completed, .failed:
        break
      }
    }
    refreshBatteryLevel()
    guard !isBatteryLow else {
      handleLowBatteryBeforeStart()
      return
    }
    isStarting = true
    defer { isStarting = false }

    var permissionWarning: String?
    do {
      try await health.requestAuthorization()
    } catch {
      permissionWarning = error.localizedDescription
    }
    do {
      try await safetyAlarm.requestAuthorization()
    } catch {
      permissionWarning = error.localizedDescription
    }
    do {
      try await runtime.requestMotionAuthorization()
    } catch {
      permissionWarning = error.localizedDescription
    }

    do {
      let startedOnWatch = activeSession == nil
      var session =
        activeSession
        ?? SleepSession(
          startedAt: Date(),
          plan: plan,
          estimatedSleepLatency: estimatedSleepLatency,
          origin: .watch
        )

      let adoptsPhoneSession = session.origin == .phone
      try runtime.schedule(for: session)
      try await runtime.confirmReservation()
      // A phone-started plan becomes Watch-owned only after watchOS accepts
      // the Smart Alarm reservation. The phone keeps its independently
      // scheduled hard-deadline alarm before and after this handoff.
      session.origin = .watch
      activeSession = session
      pendingSessionCorrection = nil
      preparedSmartAlarmSessionID = session.id
      pendingSmartAlarmSessionID = nil
      adoptedPhoneSessionID = adoptsPhoneSession ? session.id : nil
      watchAlarmStatus = .scheduled
      runtime.configure(with: session)
      persist()

      do {
        try await safetyAlarm.schedule(for: session)
        if activeSession?.id != session.id {
          await safetyAlarm.cancel(id: session.id)
        }
      } catch {
        if adoptsPhoneSession {
          runtime.cancel()
          var fallback = session
          fallback.origin = .phone
          activeSession = fallback
          preparedSmartAlarmSessionID = nil
          pendingSmartAlarmSessionID = nil
          adoptedPhoneSessionID = nil
          watchAlarmStatus = .failed
          persist()
          connectivity.send(
            WatchEvent(
              kind: .smartAlarmFailed,
              session: fallback,
              alarmStatus: .failed,
              message: error.localizedDescription
            )
          )
          presentedError = error.localizedDescription
          return
        }
        permissionWarning = error.localizedDescription
      }

      // A scheduling failure can arrive through the runtime delegate while
      // the safety notification is being prepared. Do not acknowledge a
      // handoff after that asynchronous invalidation.
      guard activeSession?.id == session.id,
        preparedSmartAlarmSessionID == session.id,
        runtimeIsPrepared
      else {
        if activeSession?.id != session.id {
          await safetyAlarm.cancel(id: session.id)
        }
        return
      }

      connectivity.send(
        WatchEvent(
          kind: startedOnWatch ? .sessionStarted : .sessionUpdated,
          session: session,
          alarmStatus: .scheduled
        )
      )
      if let permissionWarning {
        presentedError = permissionWarning
      }
      sendSmartAlarmReady(session)
    } catch {
      preparedSmartAlarmSessionID = nil
      pendingSmartAlarmSessionID = nil
      adoptedPhoneSessionID = nil
      watchAlarmStatus = .failed
      persist()
      connectivity.send(
        WatchEvent(
          kind: .smartAlarmFailed,
          session: activeSession,
          alarmStatus: .failed,
          message: error.localizedDescription
        )
      )
      presentedError = error.localizedDescription
    }
  }

  func cancelSession() async {
    guard var session = activeSession, session.origin == .watch else { return }
    runtime.cancel()
    await safetyAlarm.cancel(id: session.id)
    session.finish(at: Date(), cancelled: true)
    activeSession = nil
    pendingSessionCorrection = nil
    preparedSmartAlarmSessionID = nil
    pendingSmartAlarmSessionID = nil
    adoptedPhoneSessionID = nil
    discardMotionRecording(for: session.id)
    watchAlarmStatus = .notScheduled
    persist()
    connectivity.send(
      WatchEvent(
        kind: .sessionCancelled,
        session: session,
        alarmStatus: .notScheduled
      )
    )
  }

  func acknowledgeAlarm() async {
    guard let session = activeSession else { return }
    runtime.acknowledgeAlarm()
    await safetyAlarm.cancel(id: session.id)
    if activeSession?.id == session.id {
      completeSession(session)
    }
  }

  func setTargetSleepMinutes(_ value: Int) {
    planModifiedAt = Date()
    plan = SleepPlan(
      targetSleepMinutes: value,
      smartWindowMinutes: plan.smartWindowMinutes
    )
    persistPlanAndSync()
  }

  func setSmartWindowMinutes(_ value: Int) {
    planModifiedAt = Date()
    plan = SleepPlan(
      targetSleepMinutes: plan.targetSleepMinutes,
      smartWindowMinutes: value
    )
    persistPlanAndSync()
  }

  func applyPendingScheduleCorrection() {
    guard let corrected = pendingSessionCorrection,
      let previous = activeSession,
      runtime.state == .scheduled,
      WKApplication.shared().applicationState == .active
    else { return }

    do {
      try runtime.schedule(for: corrected)
      activeSession = corrected
      pendingSessionCorrection = nil
      preparedSmartAlarmSessionID = corrected.id
      pendingSmartAlarmSessionID = nil
      watchAlarmStatus = .scheduled
      runtime.configure(with: corrected)
      persist()
      Task { [weak self] in
        do {
          try await self?.safetyAlarm.schedule(for: corrected)
        } catch {
          try? await self?.safetyAlarm.schedule(for: previous)
          await MainActor.run { self?.presentedError = error.localizedDescription }
        }
        if self?.activeSession?.id != corrected.id {
          await self?.safetyAlarm.cancel(id: corrected.id)
        }
      }
      sendSmartAlarmReady(corrected)
    } catch {
      pendingSessionCorrection = nil
      activeSession = previous
      runtime.configure(with: previous)

      do {
        if !runtimeIsPrepared {
          try runtime.schedule(for: previous)
        }
        preparedSmartAlarmSessionID = previous.id
        watchAlarmStatus = .scheduled
        persist()
        sendSmartAlarmReady(previous)
      } catch {
        runtimeDidFail(previous, message: error.localizedDescription)
      }
      presentedError = error.localizedDescription
    }
  }

  func activatePendingSmartAlarmIfNeeded() {
    guard let activeSession,
      pendingSmartAlarmSessionID == activeSession.id,
      activeSession.schedule.windowEnd > Date()
    else { return }

    pendingActivationTask?.cancel()
    pendingActivationTask = Task { @MainActor [weak self] in
      defer { self?.pendingActivationTask = nil }
      for _ in 0..<20 {
        guard !Task.isCancelled,
          let self,
          let activeID = self.activeSession?.id,
          self.pendingSmartAlarmSessionID == activeID
        else { return }

        if WKApplication.shared().applicationState == .active {
          // `scenePhase == .active` can precede WatchKit becoming ready to
          // accept `start(at:)` by a short interval during app launch.
          try? await Task.sleep(for: .milliseconds(500))
          guard !Task.isCancelled,
            WKApplication.shared().applicationState == .active
          else { return }
          await self.startOrActivateSession()
          return
        }
        try? await Task.sleep(for: .milliseconds(250))
      }
    }
  }

  private func apply(_ payload: WatchSyncPayload) {
    if let lastPhonePayloadAt, payload.sentAt < lastPhonePayloadAt { return }
    lastPhonePayloadAt = payload.sentAt
    let incomingPlanDate = payload.planModifiedAt ?? payload.sentAt
    let shouldApplyPlan = planModifiedAt.map { incomingPlanDate >= $0 } ?? true
    if shouldApplyPlan {
      plan = payload.plan
      planModifiedAt = incomingPlanDate
    }
    estimatedSleepLatency = payload.estimatedSleepLatency

    if let cancelledID = payload.cancelledSessionID,
      activeSession?.id == cancelledID
    {
      runtime.cancel()
      activeSession = nil
      pendingSessionCorrection = nil
      preparedSmartAlarmSessionID = nil
      pendingSmartAlarmSessionID = nil
      adoptedPhoneSessionID = nil
      discardMotionRecording(for: cancelledID)
      watchAlarmStatus = .notScheduled
      runtime.configure(with: nil)
      Task { await safetyAlarm.cancel(id: cancelledID) }
    }

    let incomingCandidate =
      payload.activeSession?.id == payload.cancelledSessionID
      ? nil : payload.activeSession
    let incoming =
      (incomingCandidate?.schedule.windowEnd ?? .distantPast) > Date()
      ? incomingCandidate : nil

    if let previousSession = activeSession,
      previousSession.origin == .watch,
      previousSession.schedule.windowEnd > Date()
    {
      mergeIntoActiveWatchSession(incoming, previousSession: previousSession)
    } else {
      activeSession = incoming
      pendingSessionCorrection = nil
      runtime.configure(with: activeSession)
    }

    if let preparedID = preparedSmartAlarmSessionID,
      preparedID != activeSession?.id
    {
      preparedSmartAlarmSessionID = nil
    }
    if let adoptedID = adoptedPhoneSessionID,
      adoptedID != activeSession?.id
    {
      adoptedPhoneSessionID = nil
    }

    if let requestedID = payload.requestedSmartAlarmSessionID,
      requestedID == activeSession?.id,
      let activeSession
    {
      if preparedSmartAlarmSessionID == requestedID && pendingSessionCorrection == nil
        && runtimeIsPrepared
      {
        watchAlarmStatus = alarmStatus(for: runtime.state)
        sendSmartAlarmReady(activeSession)
      } else {
        pendingSmartAlarmSessionID = requestedID
        watchAlarmStatus = .waitingForWatch
        if WKApplication.shared().applicationState == .active {
          activatePendingSmartAlarmIfNeeded()
        } else {
          connectivity.send(
            WatchEvent(
              kind: .smartAlarmPending,
              session: activeSession,
              alarmStatus: .waitingForWatch
            )
          )
        }
      }
    } else if activeSession?.origin == .phone {
      pendingSmartAlarmSessionID = nil
      watchAlarmStatus = .notScheduled
    }
    persist()
  }

  private func mergeIntoActiveWatchSession(
    _ incoming: SleepSession?,
    previousSession: SleepSession
  ) {
    // A Watch-started session remains authoritative until the phone sends its
    // exact ID as an explicit cancellation. This prevents a delayed empty
    // application context from silently deleting a working alarm.
    guard let incoming, incoming.id == previousSession.id else { return }
    guard incoming.schedule != previousSession.schedule else { return }

    switch runtime.state {
    case .scheduled:
      // watchOS permits replacing a scheduled Smart Alarm only while the app
      // is active. Until then, keep the working schedule and matching analyzer.
      pendingSessionCorrection = incoming
      if WKApplication.shared().applicationState == .active {
        applyPendingScheduleCorrection()
      }
    case .idle, .completed, .failed:
      activeSession = incoming
      pendingSessionCorrection = nil
      runtime.configure(with: incoming)
    case .monitoring, .alerting:
      // A correction received inside the wake window is too late to safely
      // replace the running analyzer. Keep this night's known-working plan.
      pendingSessionCorrection = nil
    }
  }

  private func alarmDidTrigger(_ session: SleepSession) {
    activeSession = session
    watchAlarmStatus = .alerting
    persist()
    connectivity.send(
      WatchEvent(
        kind: .alarmTriggered,
        session: session,
        alarmStatus: .alerting
      )
    )
    Task { await safetyAlarm.cancel(id: session.id) }
  }

  private func alarmDidComplete(_ session: SleepSession) {
    completeSession(session)
  }

  private func runtimeDidFail(_ session: SleepSession, message: String) {
    guard activeSession?.id == session.id else { return }

    preparedSmartAlarmSessionID = nil
    pendingSmartAlarmSessionID = nil
    watchAlarmStatus = .failed

    if adoptedPhoneSessionID == session.id {
      var fallback = activeSession ?? session
      fallback.origin = .phone
      activeSession = fallback
      adoptedPhoneSessionID = nil
      runtime.configure(with: fallback)
      persist()
      connectivity.send(
        WatchEvent(
          kind: .smartAlarmFailed,
          session: fallback,
          alarmStatus: .failed,
          message: message
        )
      )
      Task { await safetyAlarm.cancel(id: session.id) }
    } else {
      persist()
      connectivity.send(
        WatchEvent(
          kind: .smartAlarmFailed,
          session: activeSession,
          alarmStatus: .failed,
          message: message
        )
      )
    }
    presentedError = message
  }

  private func completeSession(_ session: SleepSession) {
    Task { await processMotionRecordingIfNeeded() }
    activeSession = nil
    pendingSessionCorrection = nil
    preparedSmartAlarmSessionID = nil
    pendingSmartAlarmSessionID = nil
    adoptedPhoneSessionID = nil
    watchAlarmStatus = .completed
    persist()
    connectivity.send(
      WatchEvent(
        kind: .sessionCompleted,
        session: session,
        alarmStatus: .completed
      )
    )
    Task { await safetyAlarm.cancel(id: session.id) }
  }

  private func persistPlanAndSync() {
    persist()
    connectivity.send(
      WatchEvent(
        kind: .planUpdated,
        session: nil,
        plan: plan,
        planModifiedAt: planModifiedAt
      )
    )
  }

  private func refreshBatteryLevel() {
    let device = WKInterfaceDevice.current()
    device.isBatteryMonitoringEnabled = true
    let level = device.batteryLevel
    batteryLevel = level >= 0 ? Double(level) : nil
  }

  private func handleLowBatteryBeforeStart() {
    let message = String(localized: "watch.error_low_battery")
    presentedError = message
    guard let activeSession else { return }

    preparedSmartAlarmSessionID = nil
    pendingSmartAlarmSessionID = nil
    adoptedPhoneSessionID = nil
    watchAlarmStatus = .failed
    persist()
    connectivity.send(
      WatchEvent(
        kind: .smartAlarmFailed,
        session: activeSession,
        alarmStatus: .failed,
        message: message
      )
    )
  }

  private func beginMotionRecordingIfNeeded(for session: SleepSession) {
    guard motionOnsetObservations.contains(where: { $0.sessionID == session.id }) == false,
      motionRecordingState?.sessionID != session.id
    else { return }

    do {
      motionRecordingState = try onsetRecorder.beginRecording(for: session)
      persist()
    } catch {
      // This learning signal is optional. Smart Alarm's wake-window motion
      // monitor and both safety alarms continue even when recording is not
      // available or the plan was opened too late.
    }
  }

  private func processMotionRecordingIfNeeded() async {
    guard WKApplication.shared().applicationState == .active,
      runtime.state != .monitoring,
      runtime.state != .alerting,
      !isProcessingMotionRecording,
      let original = motionRecordingState
    else { return }
    isProcessingMotionRecording = true
    defer { isProcessingMotionRecording = false }

    let result = await onsetRecorder.process(original)
    guard motionRecordingState?.sessionID == original.sessionID else { return }

    motionRecordingState = result.state
    if let observation = result.observation {
      upsertMotionOnsetObservation(observation)
      estimatedSleepLatency =
        SleepOnsetEstimator().estimate(
          from: [],
          motionObservations: motionOnsetObservations
        ).latency
      connectivity.send(
        WatchEvent(
          kind: .motionOnsetEstimated,
          session: nil,
          onsetObservation: observation
        )
      )
      motionRecordingState = nil
    } else if result.state.finished {
      motionRecordingState = nil
    }
    persist()
  }

  private func upsertMotionOnsetObservation(_ observation: MotionOnsetObservation) {
    motionOnsetObservations.removeAll { $0.sessionID == observation.sessionID }
    motionOnsetObservations.append(observation)
    motionOnsetObservations = Array(
      motionOnsetObservations
        .sorted { $0.createdAt > $1.createdAt }
        .prefix(21)
    )
  }

  private func discardMotionRecording(for sessionID: UUID) {
    guard motionRecordingState?.sessionID == sessionID else { return }
    motionRecordingState = nil
  }

  private var runtimeIsPrepared: Bool {
    switch runtime.state {
    case .scheduled, .monitoring, .alerting: true
    case .idle, .completed, .failed: false
    }
  }

  private func alarmStatus(for state: WatchRuntimeState) -> WatchAlarmStatus {
    switch state {
    case .idle:
      if let activeID = activeSession?.id,
        pendingSmartAlarmSessionID == activeID
      {
        .waitingForWatch
      } else {
        .notScheduled
      }
    case .scheduled: .scheduled
    case .monitoring: .monitoring
    case .alerting: .alerting
    case .completed: .completed
    case .failed: .failed
    }
  }

  private func sendSmartAlarmReady(_ session: SleepSession) {
    watchAlarmStatus = alarmStatus(for: runtime.state)
    beginMotionRecordingIfNeeded(for: session)
    connectivity.send(
      WatchEvent(
        kind: .smartAlarmReady,
        session: session,
        plan: plan,
        planModifiedAt: planModifiedAt,
        alarmStatus: watchAlarmStatus
      )
    )
  }

  private func sendStateSnapshot() {
    let status: WatchAlarmStatus
    if let activeID = activeSession?.id,
      pendingSmartAlarmSessionID == activeID
    {
      status = .waitingForWatch
    } else if let activeID = activeSession?.id,
      preparedSmartAlarmSessionID == activeID
    {
      status = alarmStatus(for: runtime.state)
    } else {
      status = activeSession == nil ? .notScheduled : watchAlarmStatus
    }
    connectivity.send(
      WatchEvent(
        kind: .stateSnapshot,
        session: activeSession,
        plan: plan,
        planModifiedAt: planModifiedAt,
        alarmStatus: status,
        onsetObservation: motionOnsetObservations.first
      )
    )
  }

  private func persist() {
    localStore.save(
      PersistedWatchState(
        plan: plan,
        activeSession: activeSession,
        pendingSessionCorrection: pendingSessionCorrection,
        estimatedSleepLatency: estimatedSleepLatency,
        lastPhonePayloadAt: lastPhonePayloadAt,
        planModifiedAt: planModifiedAt,
        preparedSmartAlarmSessionID: preparedSmartAlarmSessionID,
        pendingSmartAlarmSessionID: pendingSmartAlarmSessionID,
        adoptedPhoneSessionID: adoptedPhoneSessionID,
        motionRecordingState: motionRecordingState,
        motionOnsetObservations: motionOnsetObservations
      )
    )
  }
}
