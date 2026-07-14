import SwiftUI
import UIKit

struct SettingsView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.openURL) private var openURL
  @State private var isRequesting = false

  var body: some View {
    NavigationStack {
      Form {
        Section {
          VStack(alignment: .leading, spacing: 9) {
            HStack {
              Label("settings.duration", systemImage: "bed.double.fill")
              Spacer()
              Text(SleepFormatting.duration(minutes: model.plan.targetSleepMinutes))
                .fontWeight(.semibold)
                .monospacedDigit()
            }
            Slider(
              value: Binding(
                get: { Double(model.plan.targetSleepMinutes) },
                set: { model.setTargetSleepMinutes(Int($0)) }
              ),
              in: 240...720,
              step: 15
            )
          }

          Picker(
            String(localized: "settings.window"),
            selection: Binding(
              get: { model.plan.smartWindowMinutes },
              set: { model.setSmartWindowMinutes($0) }
            )
          ) {
            ForEach([5, 10, 15], id: \.self) { value in
              Text(String(format: String(localized: "format.window_minutes"), value)).tag(value)
            }
          }
        } header: {
          Text("settings.plan")
        } footer: {
          Text("settings.plan_footer")
        }

        Section("settings.permissions") {
          SettingsPermissionRow(
            icon: "heart.text.square.fill",
            title: "settings.health",
            state: model.healthPermission
          )
          SettingsPermissionRow(
            icon: "alarm.waves.left.and.right.fill",
            title: "settings.alarm",
            state: model.alarmPermission
          )
          SettingsWatchRow(
            icon: "applewatch",
            title: "settings.watch",
            status: model.watchConnectionText,
            isReady: model.hasWatchSmartWake,
            isChecking: model.watch.connectionState == .activating
          )

          Button {
            isRequesting = true
            Task {
              await model.requestPermissions()
              isRequesting = false
            }
          } label: {
            HStack {
              Label("settings.request_access", systemImage: "checkmark.shield.fill")
              Spacer()
              if isRequesting { ProgressView() }
            }
          }
          .disabled(isRequesting)

          Button("settings.open_system") {
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            openURL(url)
          }
        }

        Section("settings.about") {
          NavigationLink {
            HowNagiWorksView()
          } label: {
            Label("settings.how", systemImage: "sparkles")
          }

          NavigationLink {
            PrivacyView()
          } label: {
            Label("settings.privacy", systemImage: "lock.shield.fill")
          }

          LabeledContent("settings.version") {
            Text(version)
              .foregroundStyle(.secondary)
          }
        }

        Section {
          Label("settings.disclaimer", systemImage: "cross.case.fill")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }
      .scrollContentBackground(.hidden)
      .background { NagiScreenBackground() }
      .navigationTitle("settings.title")
    }
  }

  private var version: String {
    let short =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    return "\(short) (\(build))"
  }
}

private struct SettingsWatchRow: View {
  let icon: String
  let title: LocalizedStringKey
  let status: String
  let isReady: Bool
  let isChecking: Bool

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .foregroundStyle(isReady ? NagiTheme.mint : Color.secondary)
        .frame(width: 24)
      Text(title)
      Spacer()
      if isChecking {
        ProgressView().controlSize(.small)
      }
      Text(status)
        .font(.caption.weight(.semibold))
        .foregroundStyle(isReady ? NagiTheme.mint : Color.secondary)
        .multilineTextAlignment(.trailing)
    }
    .accessibilityElement(children: .combine)
  }
}

private struct SettingsPermissionRow: View {
  let icon: String
  let title: LocalizedStringKey
  let state: AppPermissionState
  var missingText: LocalizedStringKey = "permission.setup"

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .foregroundStyle(tint)
        .frame(width: 24)
      Text(title)
      Spacer()
      Text(status)
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
    }
    .accessibilityElement(children: .combine)
  }

  private var status: LocalizedStringKey {
    switch state {
    case .ready: "permission.ready"
    case .denied: "permission.denied"
    case .unavailable: "permission.unavailable"
    case .notRequested: missingText
    }
  }

  private var tint: Color {
    switch state {
    case .ready: NagiTheme.mint
    case .denied, .unavailable: .red
    case .notRequested: .secondary
    }
  }
}

private struct HowNagiWorksView: View {
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        DetailHero(
          icon: "waveform.path.ecg",
          title: "how.title",
          detail: "how.intro"
        )

        DetailStep(number: 1, title: "how.step1_title", detail: "how.step1_body")
        DetailStep(number: 2, title: "how.step2_title", detail: "how.step2_body")
        DetailStep(number: 3, title: "how.step3_title", detail: "how.step3_body")

        Label("how.safety", systemImage: "shield.checkered")
          .font(.footnote)
          .foregroundStyle(.secondary)
          .nagiCard()
      }
      .padding(18)
    }
    .background { NagiScreenBackground() }
    .navigationTitle("settings.how")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct PrivacyView: View {
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        DetailHero(
          icon: "lock.shield.fill",
          title: "privacy.title",
          detail: "privacy.intro"
        )
        PrivacySection(title: "privacy.health_title", detail: "privacy.health_body")
        PrivacySection(title: "privacy.local_title", detail: "privacy.local_body")
        PrivacySection(title: "privacy.control_title", detail: "privacy.control_body")
        PrivacySection(title: "privacy.retention_title", detail: "privacy.retention_body")
      }
      .padding(18)
    }
    .background { NagiScreenBackground() }
    .navigationTitle("settings.privacy")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct DetailHero: View {
  let icon: String
  let title: LocalizedStringKey
  let detail: LocalizedStringKey

  var body: some View {
    VStack(spacing: 16) {
      Image(systemName: icon)
        .font(.system(size: 48))
        .foregroundStyle(NagiTheme.sleepGradient)
      Text(title)
        .font(.title.bold())
        .multilineTextAlignment(.center)
      Text(detail)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .lineSpacing(3)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 16)
  }
}

private struct DetailStep: View {
  let number: Int
  let title: LocalizedStringKey
  let detail: LocalizedStringKey

  var body: some View {
    HStack(alignment: .top, spacing: 14) {
      Text("\(number)")
        .font(.headline)
        .foregroundStyle(.white)
        .frame(width: 34, height: 34)
        .background(NagiTheme.sleepGradient, in: Circle())
      VStack(alignment: .leading, spacing: 5) {
        Text(title).font(.headline)
        Text(detail)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .nagiCard()
  }
}

private struct PrivacySection: View {
  let title: LocalizedStringKey
  let detail: LocalizedStringKey

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(title).font(.headline)
      Text(detail)
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .lineSpacing(3)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .nagiCard()
  }
}
