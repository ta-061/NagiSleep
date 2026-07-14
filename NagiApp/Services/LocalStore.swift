import Foundation
import NagiCore

struct PersistedAppState: Codable {
  var plan: SleepPlan = .recommended
  var activeSession: SleepSession?
  var completedOnboarding = false
  var didRequestHealthAccess = false
  var lastWatchSessionEventAt: Date?
  var planModifiedAt: Date?
  var requestedSmartAlarmSessionID: UUID?
  var watchAlarmSessionID: UUID?
  var watchAlarmStatus: WatchAlarmStatus?
  var lastWatchContactAt: Date?
  var motionOnsetObservations: [MotionOnsetObservation]?
}

final class LocalStore: @unchecked Sendable {
  private let defaults: UserDefaults
  private let key = "nagi.app-state.v1"
  private let encoder = JSONEncoder()
  private let decoder = JSONDecoder()

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    encoder.dateEncodingStrategy = .iso8601
    decoder.dateDecodingStrategy = .iso8601
  }

  func load() -> PersistedAppState {
    guard let data = defaults.data(forKey: key),
      let value = try? decoder.decode(PersistedAppState.self, from: data)
    else {
      return PersistedAppState()
    }
    return value
  }

  func save(_ state: PersistedAppState) {
    guard let data = try? encoder.encode(state) else { return }
    defaults.set(data, forKey: key)
  }
}
