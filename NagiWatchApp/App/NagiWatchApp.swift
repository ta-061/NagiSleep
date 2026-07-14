import SwiftUI

@main
struct NagiWatchApp: App {
  @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
  @State private var model = WatchSessionModel()

  var body: some Scene {
    WindowGroup {
      WatchRootView()
        .environment(model)
        .task { model.bootstrap() }
    }
  }
}
