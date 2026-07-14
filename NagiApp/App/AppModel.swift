import Foundation
import NagiCore
import Observation

enum AppPermissionState: Equatable {
  case notRequested
  case ready
  case denied
  case unavailable
}

@MainActor
@Observable
final class AppModel {
  var plan: SleepPlan {
    didSet { persistAndSync() }
  }
  var activeSession: SleepSession?
  var nights: [SleepNight] = []
  var motionOnsetObservations: [MotionOnsetObservation]
  var completedOnboarding: Bool
  var healthPermission: AppPermissionState
  var alarmPermission: AppPermissionState = .notRequested
  var watchAlarmStatus: WatchAlarmStatus
  var isLoadingHistory = false
  var presentedError: String?
  var selectedTab = 0

  @ObservationIgnored private let localStore: LocalStore
  @ObservationIgnored private let health: HealthKitService
  @ObservationIgnored private let alarms: AlarmCoordinator
  let watch: PhoneWatchConnectivity
  @ObservationIgnored private var didBootstrap = false
  @ObservationIgnored private var didRequestHealthAccess: Bool
  @ObservationIgnored private var isProcessingHealthChange = false
  @ObservationIgnored private var lastWatchSessionEventAt: Date?
  @ObservationIgnored private var planModifiedAt: Date
  @ObservationIgnored private var requestedSmartAlarmSessionID: UUID?
  @ObservationIgnored private var watchAlarmSessionID: UUID?

  init(
    localStore: LocalStore = LocalStore(),
    health: HealthKitService = HealthKitService(),
    alarms: AlarmCoordinator = AlarmCoordinator(),
    watch: PhoneWatchConnectivity = PhoneWatchConnectivity()
  ) {
    self.localStore = localStore
    self.health = health
    self.alarms = alarms
    self.watch = watch

    let persisted = localStore.load()
    plan = persisted.plan
    activeSession = persisted.activeSession
    motionOnsetObservations = persisted.motionOnsetObservations ?? []
    completedOnboarding = persisted.completedOnboarding
    didRequestHealthAccess = persisted.didRequestHealthAccess
    lastWatchSessionEventAt = persisted.lastWatchSessionEventAt
    planModifiedAt = persisted.planModifiedAt ?? Date()
    requestedSmartAlarmSessionID = persisted.requestedSmartAlarmSessionID
    watchAlarmSessionID = persisted.watchAlarmSessionID
    if let persistedStatus = persisted.watchAlarmStatus {
      watchAlarmStatus = persistedStatus
    } else if let activeID = persisted.activeSession?.id,
      persisted.watchAlarmSessionID == activeID
    {
      watchAlarmStatus = .scheduled
    } else if let activeID = persisted.activeSession?.id,
      persisted.requestedSmartAlarmSessionID == activeID
    {
      watchAlarmStatus = .waitingForWatch
    } else {
      watchAlarmStatus = .notScheduled
    }
    healthPermission =
      health.isAvailable
      ? (persisted.didRequestHealthAccess ? .ready : .notRequested)
      : .unavailable

    watch.onEvent = { [weak self] event in
      self?.handleWatchEvent(event)
    }
    watch.onActivated = { [weak self] in
      self?.watchConnectionDidActivate()
    }
    watch.lastContactAt = persisted.lastWatchContactAt
  }

  var onsetEstimate: SleepOnsetEstimate {
    SleepOnsetEstimator().estimate(
      from: nights,
      motionObservations: motionOnsetObservations
    )
  }

  var metrics: SleepMetrics {
    SleepMetrics(nights: Array(nights.prefix(14)), targetSleepMinutes: plan.targetSleepMinutes)
  }

  var hasWatchSmartWake: Bool {
    watch.canSync
  }

  var isWatchAlarmPrepared: Bool {
    guard let activeSession else { return false }
    return watchAlarmSessionID == activeSession.id && watchAlarmStatus.isPrepared
  }

  var watchConnectionText: String {
    switch watch.connectionState {
    case .unsupported: String(localized: "watch.connection.unsupported")
    case .activating: String(localized: "watch.connection.checking")
    case .notPaired: String(localized: "watch.connection.not_paired")
    case .appNotInstalled: String(localized: "watch.connection.app_missing")
    case .available: String(localized: "watch.connection.available")
    case .reachable: String(localized: "watch.connection.syncing")
    case .failed: String(localized: "watch.connection.failed")
    }
  }

  var watchAlarmText: String {
    switch watchAlarmStatus {
    case .notScheduled: watchConnectionText
    case .waitingForWatch: String(localized: "watch.alarm.waiting")
    case .scheduled: String(localized: "watch.alarm.ready")
    case .monitoring: String(localized: "watch.alarm.monitoring")
    case .alerting: String(localized: "watch.alarm.alerting")
    case .completed: String(localized: "watch.alarm.completed")
    case .failed: String(localized: "watch.alarm.fallback")
    }
  }

  func bootstrap() async {
    guard !didBootstrap else { return }
    didBootstrap = true
    watch.activate()
    alarmPermission = map(await alarms.authorizationSummary())
    await reconcileSessionState()

    if didRequestHealthAccess {
      await refreshHistory()
    }
    health.startObservingSleepChanges { [weak self] in
      await self?.healthDataDidChange()
    }
    syncToWatch()
  }

  func reconcileSessionState() async {
    guard let session = activeSession,
      Date() >= session.schedule.windowEnd.addingTimeInterval(5 * 60)
    else { return }
    await alarms.cancelAlarm(id: session.id)
    activeSession = nil
    requestedSmartAlarmSessionID = nil
    watchAlarmSessionID = nil
    watchAlarmStatus = .completed
    persistAndSync(cancelledSessionID: session.id)
  }

  func applicationDidBecomeActive() async {
    watch.activate()
    await reconcileSessionState()
    syncToWatch()
  }

  func finishOnboardingAndRequestAccess() async {
    completedOnboarding = true
    persist()
    await requestPermissions()
  }

  func finishOnboardingWithoutAccess() {
    completedOnboarding = true
    persist()
  }

  func requestPermissions() async {
    do {
      try await health.requestAuthorization()
      didRequestHealthAccess = true
      healthPermission = .ready
    } catch {
      healthPermission = health.isAvailable ? .denied : .unavailable
      presentedError = error.localizedDescription
    }

    do {
      alarmPermission = map(try await alarms.requestAuthorization())
    } catch {
      alarmPermission = .denied
      presentedError = error.localizedDescription
    }
    persist()
    await refreshHistory()
  }

  func refreshHistory() async {
    guard health.isAvailable else { return }
    isLoadingHistory = true
    defer { isLoadingHistory = false }
    do {
      nights = try await health.fetchRecentNights(days: 45)
      if didRequestHealthAccess { healthPermission = .ready }
      syncToWatch()
    } catch {
      if didRequestHealthAccess { presentedError = error.localizedDescription }
    }
  }

  func startPhoneSession() async {
    if alarmPermission != .ready || healthPermission == .notRequested {
      await requestPermissions()
    }
    guard alarmPermission == .ready else {
      presentedError = String(localized: "error.alarm_required")
      return
    }

    let now = Date()
    let session = SleepSession(
      startedAt: now,
      plan: plan,
      estimatedSleepLatency: onsetEstimate.latency,
      origin: .phone
    )
    do {
      try await alarms.scheduleSafetyAlarm(for: session)
      guard activeSession == nil else {
        await alarms.cancelAlarm(id: session.id)
        return
      }
      activeSession = session
      requestedSmartAlarmSessionID = session.id
      watchAlarmSessionID = nil
      watchAlarmStatus = hasWatchSmartWake ? .waitingForWatch : .notScheduled
      persistAndSync()
    } catch {
      presentedError = error.localizedDescription
    }
  }

  func stopActiveSession() async {
    guard var session = activeSession else { return }
    guard session.origin == .phone else {
      presentedError = String(localized: "error.manage_on_watch")
      return
    }
    session.finish(at: Date(), cancelled: true)
    await alarms.cancelAlarm(id: session.id)
    activeSession = nil
    requestedSmartAlarmSessionID = nil
    watchAlarmSessionID = nil
    watchAlarmStatus = .notScheduled
    persistAndSync(cancelledSessionID: session.id)
  }

  func setTargetSleepMinutes(_ minutes: Int) {
    planModifiedAt = Date()
    plan = SleepPlan(
      targetSleepMinutes: minutes,
      smartWindowMinutes: plan.smartWindowMinutes
    )
  }

  func setSmartWindowMinutes(_ minutes: Int) {
    planModifiedAt = Date()
    plan = SleepPlan(
      targetSleepMinutes: plan.targetSleepMinutes,
      smartWindowMinutes: minutes
    )
  }

  private func healthDataDidChange() async {
    guard !isProcessingHealthChange else { return }
    isProcessingHealthChange = true
    defer { isProcessingHealthChange = false }

    await refreshHistory()
    guard let previousSession = activeSession else { return }
    var correctedSession = previousSession
    do {
      let intervals = try await health.fetchIntervals(
        from: correctedSession.startedAt.addingTimeInterval(-5 * 60),
        to: Date()
      )
      guard
        let onset = SleepOnsetEstimator().detectOnset(
          in: intervals,
          after: correctedSession.startedAt
        ), correctedSession.detectedSleepOnset != onset
      else { return }
      guard activeSession?.id == previousSession.id else { return }

      correctedSession.applyDetectedSleepOnset(onset)
      if Date().timeIntervalSince(correctedSession.schedule.windowEnd) > 5 * 60 {
        // Health sleep stages may arrive only after the user wakes. Never turn
        // a many-minutes-late correction into a surprise immediate alarm.
        await alarms.cancelAlarm(id: correctedSession.id)
        guard activeSession?.id == previousSession.id else { return }
        activeSession = nil
        requestedSmartAlarmSessionID = nil
        watchAlarmSessionID = nil
        watchAlarmStatus = .completed
        persistAndSync(cancelledSessionID: correctedSession.id)
        return
      }
      let watchOwnsAlarm =
        watchAlarmSessionID == correctedSession.id && watchAlarmStatus.isPrepared
      // The iPhone hard-deadline alarm remains active even after Watch has
      // accepted Smart Alarm. A Watch can lose power or leave the wrist, so
      // the two devices intentionally keep independent wake paths.
      try await alarms.rescheduleSafetyAlarm(
        from: previousSession,
        to: correctedSession
      )
      guard activeSession?.id == previousSession.id else {
        await alarms.cancelAlarm(id: correctedSession.id)
        return
      }
      activeSession = correctedSession
      if watchOwnsAlarm {
        requestedSmartAlarmSessionID = correctedSession.id
        watchAlarmStatus = .waitingForWatch
      }
      persistAndSync()
    } catch {
      // `rescheduleSafetyAlarm` restores the previous alarm before returning
      // an error, so a late HealthKit correction cannot remove the wake path.
    }
  }

  private func handleWatchEvent(_ event: WatchEvent) {
    guard acceptWatchSessionEvent(event) else { return }

    switch event.kind {
    case .sessionStarted, .sessionUpdated:
      guard let incoming = event.session,
        incoming.schedule.windowEnd > Date()
      else { return }
      if let current = activeSession,
        current.id != incoming.id,
        current.startedAt > incoming.startedAt
      {
        persist()
        return
      }

      let replacedID = activeSession?.id == incoming.id ? nil : activeSession?.id
      activeSession = incoming
      if incoming.origin == .watch {
        requestedSmartAlarmSessionID = incoming.id
        watchAlarmStatus = event.alarmStatus ?? .waitingForWatch
      }
      persistAndSync(cancelledSessionID: replacedID)
      Task {
        if let replacedID { await alarms.cancelAlarm(id: replacedID) }
        do { try await synchronizePhoneSafetyAlarm(for: incoming) } catch {
          presentedError = error.localizedDescription
        }
        if activeSession?.id != incoming.id {
          await alarms.cancelAlarm(id: incoming.id)
        }
      }
    case .smartAlarmPending:
      guard let incoming = event.session,
        incoming.schedule.windowEnd > Date(),
        activeSession == nil || activeSession?.id == incoming.id
      else { return }
      activeSession = incoming
      requestedSmartAlarmSessionID = incoming.id
      watchAlarmSessionID = nil
      watchAlarmStatus = .waitingForWatch
      persistAndSync()
    case .smartAlarmReady:
      guard let incoming = event.session,
        incoming.schedule.windowEnd > Date(),
        activeSession == nil || activeSession?.id == incoming.id
      else { return }
      activeSession = incoming
      requestedSmartAlarmSessionID = nil
      watchAlarmSessionID = incoming.id
      watchAlarmStatus = event.alarmStatus ?? .scheduled
      persistAndSync()
      Task {
        do { try await alarms.scheduleSafetyAlarm(for: incoming) } catch {
          presentedError = error.localizedDescription
        }
      }
    case .smartAlarmFailed:
      if let incoming = event.session {
        guard incoming.schedule.windowEnd > Date(),
          activeSession == nil || activeSession?.id == incoming.id
        else { return }
        activeSession = incoming
      } else if activeSession == nil {
        presentedError = String(localized: "error.watch_alarm_failed")
        return
      }
      requestedSmartAlarmSessionID = nil
      watchAlarmSessionID = nil
      watchAlarmStatus = .failed
      persistAndSync()
      if let session = activeSession, session.schedule.windowEnd > Date() {
        Task {
          do { try await alarms.scheduleSafetyAlarm(for: session) } catch {
            presentedError = error.localizedDescription
          }
        }
      }
      presentedError = String(localized: "error.watch_alarm_failed")
    case .sessionCancelled:
      guard let id = event.session?.id else { return }
      if activeSession?.id == id {
        activeSession = nil
        requestedSmartAlarmSessionID = nil
        watchAlarmSessionID = nil
        watchAlarmStatus = .notScheduled
        persistAndSync(cancelledSessionID: id)
      } else {
        persist()
      }
      Task { await alarms.cancelAlarm(id: id) }
    case .alarmTriggered:
      guard let incoming = event.session else { return }
      activeSession = incoming
      requestedSmartAlarmSessionID = nil
      watchAlarmSessionID = incoming.id
      watchAlarmStatus = .alerting
      persist()
      Task { await alarms.cancelAlarm(id: incoming.id) }
    case .sessionCompleted:
      guard let id = event.session?.id else { return }
      if activeSession?.id == id { activeSession = nil }
      requestedSmartAlarmSessionID = nil
      watchAlarmSessionID = nil
      watchAlarmStatus = .completed
      persistAndSync()
      Task { await alarms.cancelAlarm(id: id) }
    case .planUpdated:
      guard let updatedPlan = event.plan else { return }
      let incomingDate = event.planModifiedAt ?? event.createdAt
      guard incomingDate >= planModifiedAt else { return }
      planModifiedAt = incomingDate
      plan = updatedPlan
    case .motionOnsetEstimated:
      guard let observation = event.onsetObservation else { return }
      upsertMotionOnsetObservation(observation)
      persistAndSync()
    case .stateSnapshot:
      applyWatchSnapshot(event)
    }
  }

  private func applyWatchSnapshot(_ event: WatchEvent) {
    if let observation = event.onsetObservation {
      upsertMotionOnsetObservation(observation)
    }

    if let updatedPlan = event.plan {
      let incomingDate = event.planModifiedAt ?? event.createdAt
      if incomingDate >= planModifiedAt {
        planModifiedAt = incomingDate
        plan = updatedPlan
      }
    }

    if let incoming = event.session {
      guard incoming.schedule.windowEnd > Date() else {
        if activeSession == nil || activeSession?.id == incoming.id
          || activeSession?.origin == .watch
        {
          activeSession = nil
          requestedSmartAlarmSessionID = nil
          watchAlarmSessionID = nil
          watchAlarmStatus = .completed
          Task { await alarms.cancelAlarm(id: incoming.id) }
        }
        persist()
        return
      }
      if activeSession == nil || activeSession?.id == incoming.id || incoming.origin == .watch {
        activeSession = incoming
      }
      if event.alarmStatus?.isPrepared == true {
        requestedSmartAlarmSessionID = nil
        watchAlarmSessionID = incoming.id
        watchAlarmStatus = event.alarmStatus ?? .scheduled
        Task {
          do { try await alarms.scheduleSafetyAlarm(for: incoming) } catch {
            presentedError = error.localizedDescription
          }
        }
      } else if event.alarmStatus == .waitingForWatch {
        requestedSmartAlarmSessionID = incoming.id
        watchAlarmSessionID = nil
        watchAlarmStatus = .waitingForWatch
      } else if event.alarmStatus == .failed {
        requestedSmartAlarmSessionID = nil
        watchAlarmSessionID = nil
        watchAlarmStatus = .failed
        Task {
          do { try await alarms.scheduleSafetyAlarm(for: incoming) } catch {
            presentedError = error.localizedDescription
          }
        }
      }
    } else if activeSession == nil || activeSession?.origin == .watch {
      if activeSession?.origin == .watch { activeSession = nil }
      requestedSmartAlarmSessionID = nil
      watchAlarmSessionID = nil
      watchAlarmStatus = event.alarmStatus ?? .notScheduled
    }
    persist()
  }

  private func acceptWatchSessionEvent(_ event: WatchEvent) -> Bool {
    guard event.kind != .planUpdated, event.kind != .motionOnsetEstimated else {
      return true
    }
    if let lastWatchSessionEventAt, event.createdAt < lastWatchSessionEventAt {
      return false
    }
    lastWatchSessionEventAt = event.createdAt
    return true
  }

  private func synchronizePhoneSafetyAlarm(for session: SleepSession) async throws {
    guard session.schedule.windowEnd > Date() else {
      await alarms.cancelAlarm(id: session.id)
      return
    }
    try await alarms.scheduleSafetyAlarm(for: session)
  }

  private func watchConnectionDidActivate() {
    if let activeSession, activeSession.origin == .phone,
      watchAlarmSessionID != activeSession.id
    {
      requestedSmartAlarmSessionID = activeSession.id
      watchAlarmStatus = hasWatchSmartWake ? .waitingForWatch : .notScheduled
      persist()
    }
    if let activeSession, activeSession.schedule.windowEnd > Date() {
      Task {
        do { try await alarms.scheduleSafetyAlarm(for: activeSession) } catch {
          presentedError = error.localizedDescription
        }
      }
    }
    syncToWatch()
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

  private func persistAndSync(cancelledSessionID: UUID? = nil) {
    persist()
    syncToWatch(cancelledSessionID: cancelledSessionID)
  }

  private func persist() {
    localStore.save(
      PersistedAppState(
        plan: plan,
        activeSession: activeSession,
        completedOnboarding: completedOnboarding,
        didRequestHealthAccess: didRequestHealthAccess,
        lastWatchSessionEventAt: lastWatchSessionEventAt,
        planModifiedAt: planModifiedAt,
        requestedSmartAlarmSessionID: requestedSmartAlarmSessionID,
        watchAlarmSessionID: watchAlarmSessionID,
        watchAlarmStatus: watchAlarmStatus,
        lastWatchContactAt: watch.lastContactAt,
        motionOnsetObservations: motionOnsetObservations
      )
    )
  }

  private func syncToWatch(cancelledSessionID: UUID? = nil) {
    watch.sync(
      WatchSyncPayload(
        plan: plan,
        activeSession: activeSession,
        estimatedSleepLatency: onsetEstimate.latency,
        planModifiedAt: planModifiedAt,
        cancelledSessionID: cancelledSessionID,
        requestedSmartAlarmSessionID: requestedSmartAlarmSessionID
      )
    )
  }

  private func map(_ state: AlarmAuthorizationSummary) -> AppPermissionState {
    switch state {
    case .unknown: .notRequested
    case .authorized: .ready
    case .denied: .denied
    }
  }
}
