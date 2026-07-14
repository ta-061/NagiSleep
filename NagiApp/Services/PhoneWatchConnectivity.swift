import Foundation
import NagiCore
import Observation
@preconcurrency import WatchConnectivity

enum PhoneWatchConnectionState: Equatable {
  case unsupported
  case activating
  case notPaired
  case appNotInstalled
  case available
  case reachable
  case failed
}

@MainActor
@Observable
final class PhoneWatchConnectivity: NSObject {
  var connectionState: PhoneWatchConnectionState = .activating
  var isPaired = false
  var isWatchAppInstalled = false
  var isReachable = false
  var lastContactAt: Date?
  var onEvent: ((WatchEvent) -> Void)?
  var onActivated: (() -> Void)?

  @ObservationIgnored private let encoder = JSONEncoder()
  @ObservationIgnored private let decoder = JSONDecoder()
  @ObservationIgnored private var pendingPayload: WatchSyncPayload?
  @ObservationIgnored private var session: WCSession? {
    WCSession.isSupported() ? .default : nil
  }

  override init() {
    super.init()
    encoder.dateEncodingStrategy = .iso8601
    decoder.dateDecodingStrategy = .iso8601
  }

  var canSync: Bool {
    isPaired && isWatchAppInstalled && connectionState != .activating
      && connectionState != .failed
  }

  func activate() {
    guard let session else {
      connectionState = .unsupported
      return
    }
    session.delegate = self
    if session.activationState == .activated {
      completeActivation(session, succeeded: true)
    } else {
      connectionState = .activating
      session.activate()
    }
  }

  /// Stores only the latest state while activation is in progress. Once the
  /// session activates, application context guarantees that a Watch opening
  /// later still receives this state even when live messaging is unavailable.
  func sync(_ payload: WatchSyncPayload) {
    pendingPayload = payload
    flushPendingPayloadIfPossible()
  }

  private func completeActivation(_ session: WCSession, succeeded: Bool) {
    guard succeeded, session.activationState == .activated else {
      connectionState = .failed
      isPaired = false
      isWatchAppInstalled = false
      isReachable = false
      return
    }
    refreshStatus(from: session)
    onActivated?()
    flushPendingPayloadIfPossible()
  }

  private func refreshStatus(from session: WCSession) {
    guard session.activationState == .activated else {
      connectionState = .activating
      return
    }
    isPaired = session.isPaired
    isWatchAppInstalled = session.isWatchAppInstalled
    isReachable = session.isReachable

    if !isPaired {
      connectionState = .notPaired
    } else if !isWatchAppInstalled {
      connectionState = .appNotInstalled
    } else if isReachable {
      connectionState = .reachable
    } else {
      connectionState = .available
    }
  }

  private func flushPendingPayloadIfPossible() {
    guard let session, session.activationState == .activated,
      let payload = pendingPayload,
      let data = try? encoder.encode(payload)
    else { return }

    let context: [String: Any] = ["payload": data]
    do {
      try session.updateApplicationContext(context)
      pendingPayload = nil
    } catch {
      // Keep the newest payload and retry after the next activation/state
      // callback. Dropping it here caused the original first-launch race.
      connectionState = .failed
      return
    }

    guard session.isReachable else { return }
    session.sendMessage(
      context,
      replyHandler: { [weak self] _ in
        Task { @MainActor in self?.markContact() }
      },
      errorHandler: nil
    )
  }

  private func receiveEventData(_ data: Data) {
    guard let event = try? decoder.decode(WatchEvent.self, from: data) else { return }
    markContact()
    onEvent?(event)
  }

  private func markContact() {
    lastContactAt = Date()
    if isPaired && isWatchAppInstalled && isReachable {
      connectionState = .reachable
    }
  }
}

extension PhoneWatchConnectivity: WCSessionDelegate {
  nonisolated func session(
    _ session: WCSession,
    activationDidCompleteWith activationState: WCSessionActivationState,
    error: (any Error)?
  ) {
    let succeeded = activationState == .activated && error == nil
    Task { @MainActor in
      self.completeActivation(session, succeeded: succeeded)
    }
  }

  nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
    Task { @MainActor in
      self.connectionState = .activating
      self.isReachable = false
    }
  }

  nonisolated func sessionDidDeactivate(_ session: WCSession) {
    Task { @MainActor in
      self.connectionState = .activating
      self.isReachable = false
    }
    session.activate()
  }

  nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
    Task { @MainActor in
      self.refreshStatus(from: session)
      self.flushPendingPayloadIfPossible()
    }
  }

  nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
    Task { @MainActor in
      self.refreshStatus(from: session)
      self.onActivated?()
      self.flushPendingPayloadIfPossible()
    }
  }

  nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    guard let data = message["event"] as? Data else { return }
    Task { @MainActor in self.receiveEventData(data) }
  }

  nonisolated func session(
    _ session: WCSession,
    didReceiveMessage message: [String: Any],
    replyHandler: @escaping ([String: Any]) -> Void
  ) {
    if let data = message["event"] as? Data {
      Task { @MainActor in self.receiveEventData(data) }
    }
    replyHandler(["received": true])
  }

  nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
    guard let data = userInfo["event"] as? Data else { return }
    Task { @MainActor in self.receiveEventData(data) }
  }
}
