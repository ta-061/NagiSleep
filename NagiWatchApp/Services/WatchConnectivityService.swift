import Foundation
import NagiCore
import Observation
@preconcurrency import WatchConnectivity

enum WatchPhoneConnectionState: Equatable {
  case unsupported
  case activating
  case companionNotInstalled
  case available
  case reachable
  case failed
}

@MainActor
@Observable
final class WatchConnectivityService: NSObject {
  var connectionState: WatchPhoneConnectionState = .activating
  var isReachable = false
  var lastContactAt: Date?
  var onPayload: ((WatchSyncPayload) -> Void)?
  var onActivated: (() -> Void)?

  @ObservationIgnored private let encoder = JSONEncoder()
  @ObservationIgnored private let decoder = JSONDecoder()
  @ObservationIgnored private var pendingEvents: [WatchEvent] = []
  @ObservationIgnored private var session: WCSession? {
    WCSession.isSupported() ? .default : nil
  }

  override init() {
    super.init()
    encoder.dateEncodingStrategy = .iso8601
    decoder.dateDecodingStrategy = .iso8601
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

  /// Events are durable: when live messaging is unavailable they are queued
  /// by WatchConnectivity and delivered to the iPhone later. State snapshots
  /// are coalesced while activation is pending to avoid replaying stale state.
  func send(_ event: WatchEvent) {
    guard let session, session.activationState == .activated else {
      enqueue(event)
      return
    }
    transmit(event, using: session)
  }

  private func completeActivation(_ session: WCSession, succeeded: Bool) {
    guard succeeded, session.activationState == .activated else {
      connectionState = .failed
      isReachable = false
      return
    }
    refreshStatus(from: session)

    if let data = session.receivedApplicationContext["payload"] as? Data {
      receivePayloadData(data)
    }
    flushPendingEvents(using: session)
    onActivated?()
  }

  private func refreshStatus(from session: WCSession) {
    guard session.activationState == .activated else {
      connectionState = .activating
      return
    }
    isReachable = session.isReachable
    if !session.isCompanionAppInstalled {
      connectionState = .companionNotInstalled
    } else if isReachable {
      connectionState = .reachable
    } else {
      connectionState = .available
    }
  }

  private func enqueue(_ event: WatchEvent) {
    if event.kind == .stateSnapshot {
      pendingEvents.removeAll { $0.kind == .stateSnapshot }
    }
    pendingEvents.append(event)
  }

  private func flushPendingEvents(using session: WCSession) {
    let events = pendingEvents
    pendingEvents.removeAll(keepingCapacity: true)
    for event in events {
      transmit(event, using: session)
    }
  }

  private func transmit(_ event: WatchEvent, using session: WCSession) {
    guard let data = try? encoder.encode(event) else { return }
    let dictionary: [String: Any] = ["event": data]

    // transferUserInfo is the durable path. sendMessage is an additional fast
    // path while both apps are reachable; duplicate events retain the same
    // timestamp and are discarded by the phone's ordering guard.
    session.transferUserInfo(dictionary)
    guard session.isReachable else { return }
    session.sendMessage(
      dictionary,
      replyHandler: { [weak self] _ in
        Task { @MainActor in self?.markContact() }
      },
      errorHandler: nil
    )
  }

  private func receivePayloadData(_ data: Data) {
    guard let payload = try? decoder.decode(WatchSyncPayload.self, from: data) else { return }
    markContact()
    onPayload?(payload)
  }

  private func markContact() {
    lastContactAt = Date()
    if isReachable { connectionState = .reachable }
  }
}

extension WatchConnectivityService: WCSessionDelegate {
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

  nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
    Task { @MainActor in self.refreshStatus(from: session) }
  }

  nonisolated func sessionCompanionAppInstalledDidChange(_ session: WCSession) {
    Task { @MainActor in self.refreshStatus(from: session) }
  }

  nonisolated func session(
    _ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]
  ) {
    guard let data = applicationContext["payload"] as? Data else { return }
    Task { @MainActor in self.receivePayloadData(data) }
  }

  nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    guard let data = message["payload"] as? Data else { return }
    Task { @MainActor in self.receivePayloadData(data) }
  }

  nonisolated func session(
    _ session: WCSession,
    didReceiveMessage message: [String: Any],
    replyHandler: @escaping ([String: Any]) -> Void
  ) {
    if let data = message["payload"] as? Data {
      Task { @MainActor in self.receivePayloadData(data) }
    }
    replyHandler(["received": true])
  }
}
