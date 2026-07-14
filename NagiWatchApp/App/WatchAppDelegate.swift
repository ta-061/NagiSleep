@preconcurrency import WatchKit

@MainActor
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
  func handle(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
    SmartAlarmRuntimeController.shared.recover(extendedRuntimeSession)
  }
}
