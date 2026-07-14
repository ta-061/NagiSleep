import Foundation
import NagiCore

struct PersistedWatchState: Codable {
  var plan: SleepPlan = .recommended
  var activeSession: SleepSession?
  var pendingSessionCorrection: SleepSession?
  var estimatedSleepLatency: TimeInterval = 15 * 60
  var lastPhonePayloadAt: Date?
  var planModifiedAt: Date?
  var preparedSmartAlarmSessionID: UUID?
  var pendingSmartAlarmSessionID: UUID?
  var adoptedPhoneSessionID: UUID?
  var motionRecordingState: WatchMotionRecordingState?
  var motionOnsetObservations: [MotionOnsetObservation]?
}

final class WatchLocalStore: @unchecked Sendable {
  private let defaults: UserDefaults
  private let key = "nagi.watch-state.v1"
  private let encoder = JSONEncoder()
  private let decoder = JSONDecoder()

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    encoder.dateEncodingStrategy = .iso8601
    decoder.dateDecodingStrategy = .iso8601
  }

  func load() -> PersistedWatchState {
    guard let data = defaults.data(forKey: key),
      let value = try? decoder.decode(PersistedWatchState.self, from: data)
    else {
      return PersistedWatchState()
    }
    return value
  }

  func save(_ state: PersistedWatchState) {
    guard let data = try? encoder.encode(state) else { return }
    defaults.set(data, forKey: key)
  }
}
