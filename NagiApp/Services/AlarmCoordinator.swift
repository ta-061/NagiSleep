import Foundation
import NagiCore
import SwiftUI
import UserNotifications

#if canImport(AlarmKit)
  import AlarmKit
#endif

enum AlarmAuthorizationSummary: Equatable, Sendable {
  case unknown
  case authorized
  case denied
}

@MainActor
final class AlarmCoordinator {
  private let notifications = UNUserNotificationCenter.current()

  func authorizationSummary() async -> AlarmAuthorizationSummary {
    let settings = await notifications.notificationSettings()
    let notificationsAuthorized = Self.notificationsAreAuthorized(settings)

    #if canImport(AlarmKit)
      if #available(iOS 26.0, *) {
        switch AlarmManager.shared.authorizationState {
        case .authorized: return .authorized
        case .denied:
          return notificationsAuthorized ? .authorized : .denied
        case .notDetermined:
          return notificationsAuthorized ? .authorized : .unknown
        @unknown default: break
        }
      }
    #endif

    if notificationsAuthorized { return .authorized }
    return settings.authorizationStatus == .notDetermined ? .unknown : .denied
  }

  func requestAuthorization() async throws -> AlarmAuthorizationSummary {
    var notificationsAuthorized = false
    var notificationError: (any Error)?
    do {
      _ = try await notifications.requestAuthorization(options: [.alert, .sound])
      let settings = await notifications.notificationSettings()
      notificationsAuthorized = Self.notificationsAreAuthorized(settings)
    } catch {
      notificationError = error
    }

    #if canImport(AlarmKit)
      if #available(iOS 26.0, *) {
        do {
          let state = try await AlarmManager.shared.requestAuthorization()
          switch state {
          case .authorized: return .authorized
          case .denied:
            return notificationsAuthorized ? .authorized : .denied
          case .notDetermined:
            return notificationsAuthorized ? .authorized : .unknown
          @unknown default:
            return notificationsAuthorized ? .authorized : .unknown
          }
        } catch {
          if notificationsAuthorized { return .authorized }
          if let notificationError { throw notificationError }
          throw error
        }
      }
    #endif

    if let notificationError { throw notificationError }
    return notificationsAuthorized ? .authorized : .denied
  }

  /// Schedules the non-negotiable edge of the smart window. The Watch may
  /// wake the user earlier; this safety alarm ensures the requested latest
  /// time is still covered if live sensor evaluation is unavailable.
  func scheduleSafetyAlarm(for session: SleepSession) async throws {
    await cancelAlarm(id: session.id)

    #if canImport(AlarmKit)
      if #available(iOS 26.0, *), AlarmManager.shared.authorizationState == .authorized {
        do {
          try await scheduleWithAlarmKit(session)
          return
        } catch {
          // A local notification is a deliberately weaker but useful
          // fallback on unsupported or temporarily unavailable systems.
        }
      }
    #endif

    try await scheduleLocalNotification(session)
  }

  /// Replaces a corrected alarm and restores the known-working schedule if
  /// every delivery path for the replacement fails.
  func rescheduleSafetyAlarm(
    from previousSession: SleepSession,
    to correctedSession: SleepSession
  ) async throws {
    do {
      try await scheduleSafetyAlarm(for: correctedSession)
    } catch {
      try? await scheduleSafetyAlarm(for: previousSession)
      throw error
    }
  }

  func cancelAlarm(id: UUID) async {
    #if canImport(AlarmKit)
      if #available(iOS 26.0, *) {
        try? AlarmManager.shared.cancel(id: id)
      }
    #endif
    notifications.removePendingNotificationRequests(withIdentifiers: [notificationID(id)])
  }

  #if canImport(AlarmKit)
    @available(iOS 26.0, *)
    private func scheduleWithAlarmKit(_ session: SleepSession) async throws {
      let alert = alarmPresentationAlert()
      let presentation = AlarmPresentation(alert: alert)
      let attributes = AlarmAttributes<NagiAlarmMetadata>(
        presentation: presentation,
        metadata: NagiAlarmMetadata(sessionID: session.id),
        tintColor: Color(red: 0.36, green: 0.83, blue: 0.76)
      )
      let configuration = AlarmManager.AlarmConfiguration<NagiAlarmMetadata>.alarm(
        schedule: .fixed(session.schedule.windowEnd),
        attributes: attributes
      )
      _ = try await AlarmManager.shared.schedule(id: session.id, configuration: configuration)
    }

    @available(iOS 26.0, *)
    private func alarmPresentationAlert() -> AlarmPresentation.Alert {
      let title = LocalizedStringResource("alarm.kit_title")
      if #available(iOS 26.1, *) {
        return AlarmPresentation.Alert(title: title)
      }

      return AlarmPresentation.Alert(
        title: title,
        stopButton: AlarmButton(
          text: LocalizedStringResource("alarm.stop"),
          textColor: .white,
          systemImageName: "stop.fill"
        )
      )
    }
  #endif

  private func scheduleLocalNotification(_ session: SleepSession) async throws {
    let settings = await notifications.notificationSettings()
    guard Self.notificationsAreAuthorized(settings) else {
      throw AlarmCoordinatorError.notificationsUnavailable
    }

    let content = UNMutableNotificationContent()
    content.title = String(localized: "alarm.notification_title")
    content.body = String(localized: "alarm.notification_body")
    content.sound = .default
    #if DEBUG
      content.interruptionLevel = .active
    #else
      content.interruptionLevel = .timeSensitive
    #endif
    content.userInfo = ["sessionID": session.id.uuidString]

    let interval = max(1, session.schedule.windowEnd.timeIntervalSinceNow)
    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
    let request = UNNotificationRequest(
      identifier: notificationID(session.id),
      content: content,
      trigger: trigger
    )
    try await notifications.add(request)
  }

  private func notificationID(_ id: UUID) -> String {
    "nagi.safety.\(id.uuidString)"
  }

  private static func notificationsAreAuthorized(
    _ settings: UNNotificationSettings
  ) -> Bool {
    let baseAuthorization =
      settings.authorizationStatus == .authorized
      && settings.alertSetting == .enabled
      && settings.soundSetting == .enabled

    #if DEBUG
      return baseAuthorization
    #else
      return baseAuthorization
        && settings.timeSensitiveSetting == .enabled
    #endif
  }
}

private enum AlarmCoordinatorError: LocalizedError {
  case notificationsUnavailable

  var errorDescription: String? {
    String(localized: "error.alarm_required")
  }
}

#if canImport(AlarmKit)
  @available(iOS 26.0, *)
  private struct NagiAlarmMetadata: AlarmMetadata {
    let sessionID: UUID
  }
#endif
