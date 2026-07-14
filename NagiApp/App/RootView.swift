import SwiftUI

struct RootView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    Group {
      if model.completedOnboarding {
        MainTabView()
      } else {
        OnboardingView()
      }
    }
    .tint(NagiTheme.mint)
    .alert(
      String(localized: "error.title"),
      isPresented: Binding(
        get: { model.presentedError != nil },
        set: { if !$0 { model.presentedError = nil } }
      )
    ) {
      Button(String(localized: "common.ok"), role: .cancel) {
        model.presentedError = nil
      }
    } message: {
      Text(model.presentedError ?? "")
    }
  }
}

private struct MainTabView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    TabView(selection: $model.selectedTab) {
      TonightView()
        .tabItem { Label("tab.tonight", systemImage: "moon.stars.fill") }
        .tag(0)

      SleepHistoryView()
        .tabItem { Label("tab.history", systemImage: "chart.bar.xaxis") }
        .tag(1)

      SettingsView()
        .tabItem { Label("tab.settings", systemImage: "slider.horizontal.3") }
        .tag(2)
    }
  }
}
