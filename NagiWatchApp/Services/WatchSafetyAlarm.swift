import Foundation
import NagiCore
import UserNotifications

actor WatchSafetyAlarm {
  private let center = UNUserNotificationCenter.current()

  func requestAuthorization() async throws {
    let granted = try await center.requestAuthorization(options: [.alert, .sound])
    guard granted else { throw WatchSafetyAlarmError.denied }
  }

  func schedule(for session: SleepSession) async throws {
    cancel(id: session.id)
    let content = UNMutableNotificationContent()
    content.title = String(localized: "watch.alarm_title")
    content.body = String(localized: "watch.alarm_body")
    content.sound = .default
    content.userInfo = ["sessionID": session.id.uuidString]
    let interval = max(1, session.schedule.windowEnd.timeIntervalSinceNow)
    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
    try await center.add(
      UNNotificationRequest(
        identifier: identifier(session.id),
        content: content,
        trigger: trigger
      )
    )
  }

  func cancel(id: UUID) {
    center.removePendingNotificationRequests(withIdentifiers: [identifier(id)])
  }

  private func identifier(_ id: UUID) -> String {
    "nagi.watch.safety.\(id.uuidString)"
  }
}

private enum WatchSafetyAlarmError: LocalizedError {
  case denied

  var errorDescription: String? {
    String(localized: "watch.error_notifications_denied")
  }
}
