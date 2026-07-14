import NagiCore
import SwiftUI

struct WatchRootView: View {
  @Environment(WatchSessionModel.self) private var model
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    NavigationStack {
      Group {
        switch model.runtime.state {
        case .monitoring:
          WatchMonitoringView()
        case .alerting:
          WatchWakeView()
        default:
          if let session = model.activeSession {
            WatchActiveView(session: session)
          } else {
            WatchPlanView()
          }
        }
      }
      .containerBackground(
        LinearGradient(
          colors: [Color.black, Color(red: 0.05, green: 0.08, blue: 0.16)],
          startPoint: .top,
          endPoint: .bottom
        ),
        for: .navigation
      )
    }
    .tint(WatchTheme.mint)
    .alert(
      String(localized: "watch.error_title"),
      isPresented: Binding(
        get: { model.presentedError != nil },
        set: { if !$0 { model.presentedError = nil } }
      )
    ) {
      Button(String(localized: "watch.ok"), role: .cancel) {
        model.presentedError = nil
      }
    } message: {
      Text(model.presentedError ?? "")
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        model.applicationDidBecomeActive()
      }
    }
  }
}

enum WatchTheme {
  static let mint = Color(red: 0.28, green: 0.88, blue: 0.76)
  static let violet = Color(red: 0.58, green: 0.45, blue: 0.96)
  static let gradient = LinearGradient(
    colors: [violet, Color(red: 0.34, green: 0.62, blue: 1), mint],
    startPoint: .topLeading,
    endPoint: .bottomTrailing
  )
}

struct WatchPlanView: View {
  @Environment(WatchSessionModel.self) private var model

  var body: some View {
    ScrollView {
      VStack(spacing: 12) {
        ZStack {
          Circle()
            .fill(WatchTheme.gradient.opacity(0.18))
            .frame(width: 70, height: 70)
          Image(systemName: "moon.stars.fill")
            .font(.system(size: 31))
            .foregroundStyle(WatchTheme.gradient)
        }
        .accessibilityHidden(true)

        VStack(spacing: 2) {
          Text("watch.after_sleep")
            .font(.caption2)
            .foregroundStyle(.secondary)
          Text(watchDuration(model.plan.targetSleepMinutes))
            .font(.system(size: 29, weight: .bold, design: .rounded))
            .minimumScaleFactor(0.8)
        }

        VStack(spacing: 3) {
          Text("watch.wake_window")
            .font(.caption2)
            .foregroundStyle(.secondary)
          Text(
            "\(watchTime(model.proposedSchedule.windowStart))–\(watchTime(model.proposedSchedule.windowEnd))"
          )
          .font(.subheadline.weight(.semibold))
          .monospacedDigit()
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))

        if model.isBatteryLow {
          Label("watch.battery_low", systemImage: "battery.25percent")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.orange)
            .multilineTextAlignment(.center)
        } else if let batteryText = model.batteryText {
          Label(batteryText, systemImage: "battery.75percent")
            .font(.caption2)
            .foregroundStyle(.secondary)
        }

        Button {
          Task { await model.startOrActivateSession() }
        } label: {
          HStack {
            if model.isStarting {
              ProgressView().tint(.white)
            } else {
              Image(systemName: "moon.fill")
              Text("watch.start").fontWeight(.semibold)
            }
          }
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(WatchTheme.mint)
        .disabled(model.isStarting)

        NavigationLink {
          WatchSettingsView()
        } label: {
          Label("watch.adjust", systemImage: "slider.horizontal.3")
        }
        .font(.caption)

        Label(model.phoneConnectionText, systemImage: "iphone.radiowaves.left.and.right")
          .font(.caption2)
          .foregroundStyle(.secondary)

        Label("watch.sleep_focus_hint", systemImage: "moon.circle")
          .font(.caption2)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      }
      .padding(.horizontal, 3)
    }
    .navigationTitle("Nagi")
    .navigationBarTitleDisplayMode(.inline)
  }
}

struct WatchActiveView: View {
  @Environment(WatchSessionModel.self) private var model
  let session: SleepSession

  var body: some View {
    ScrollView {
      VStack(spacing: 13) {
        Image(systemName: "moon.zzz.fill")
          .font(.system(size: 40))
          .foregroundStyle(WatchTheme.gradient)
          .symbolEffect(.breathe, options: .repeating)

        VStack(spacing: 3) {
          Text(model.isWatchAlarmPrepared ? "watch.ready" : "watch.phone_plan")
            .font(.headline)
          Text(statusDetail)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }

        VStack(spacing: 2) {
          Text("watch.wake_window")
            .font(.caption2)
            .foregroundStyle(.secondary)
          Text(
            "\(watchTime(session.schedule.windowStart))–\(watchTime(session.schedule.windowEnd))"
          )
          .font(.title3.bold())
          .monospacedDigit()
        }
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))

        if session.origin == .phone && !model.isWatchAlarmPrepared {
          Label("watch.manage_on_phone", systemImage: "iphone")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }

        if model.isBatteryLow {
          Label("watch.battery_low", systemImage: "battery.25percent")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.orange)
            .multilineTextAlignment(.center)
        }

        if model.needsWatchActivation {
          Button {
            Task { await model.startOrActivateSession() }
          } label: {
            Label("watch.enable", systemImage: "applewatch.radiowaves.left.and.right")
              .font(.caption.weight(.semibold))
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.borderedProminent)
          .tint(WatchTheme.mint)
        }

        if session.origin == .watch && model.isWatchAlarmPrepared {
          Button(role: .destructive) {
            Task { await model.cancelSession() }
          } label: {
            Text("watch.cancel")
              .font(.caption.weight(.semibold))
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.bordered)
        }
      }
      .padding(.horizontal, 3)
    }
    .navigationTitle("Nagi")
    .navigationBarTitleDisplayMode(.inline)
  }

  private var statusDetail: LocalizedStringKey {
    if !model.isWatchAlarmPrepared {
      return "watch.phone_plan_body"
    }
    return session.usesDetectedOnset ? "watch.onset_detected" : "watch.onset_estimated"
  }
}

struct WatchMonitoringView: View {
  @Environment(WatchSessionModel.self) private var model

  var body: some View {
    ScrollView {
      VStack(spacing: 11) {
        Gauge(value: model.runtime.lightSleepScore, in: 0...1) {
          Image(systemName: "waveform.path.ecg")
        } currentValueLabel: {
          Image(systemName: "moon.fill")
            .foregroundStyle(WatchTheme.mint)
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(WatchTheme.gradient)
        .scaleEffect(1.65)
        .frame(height: 90)

        Text("watch.monitoring")
          .font(.headline)
        Text("watch.monitoring_body")
          .font(.caption2)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)

        if let bpm = model.runtime.latestHeartRate {
          Label(
            String(format: String(localized: "watch.bpm"), Int(bpm.rounded())),
            systemImage: "heart.fill"
          )
          .font(.caption2.weight(.semibold))
          .foregroundStyle(.pink)
        }
      }
      .padding(.horizontal, 8)
    }
    .accessibilityElement(children: .combine)
  }
}

struct WatchWakeView: View {
  @Environment(WatchSessionModel.self) private var model

  var body: some View {
    ScrollView {
      VStack(spacing: 13) {
        Image(systemName: "sun.horizon.fill")
          .font(.system(size: 46))
          .foregroundStyle(.yellow)
          .symbolEffect(.pulse, options: .repeating)
        Text("watch.good_morning")
          .font(.title3.bold())
        Text("watch.wake_body")
          .font(.caption)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)

        Button {
          Task { await model.acknowledgeAlarm() }
        } label: {
          Label("watch.stop", systemImage: "stop.fill")
            .fontWeight(.semibold)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(WatchTheme.mint)
      }
      .padding(.horizontal, 7)
    }
  }
}

struct WatchSettingsView: View {
  @Environment(WatchSessionModel.self) private var model

  var body: some View {
    List {
      Picker(
        String(localized: "watch.duration"),
        selection: Binding(
          get: { model.plan.targetSleepMinutes },
          set: { model.setTargetSleepMinutes($0) }
        )
      ) {
        ForEach(Array(stride(from: 240, through: 720, by: 15)), id: \.self) { value in
          Text(watchDuration(value)).tag(value)
        }
      }

      Picker(
        String(localized: "watch.window"),
        selection: Binding(
          get: { model.plan.smartWindowMinutes },
          set: { model.setSmartWindowMinutes($0) }
        )
      ) {
        ForEach([5, 10, 15], id: \.self) { value in
          Text(String(format: String(localized: "watch.window_minutes"), value)).tag(value)
        }
      }

      Section {
        Label("watch.safety_info", systemImage: "shield.checkered")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }
    }
    .navigationTitle("watch.settings")
  }
}

private func watchTime(_ date: Date) -> String {
  date.formatted(date: .omitted, time: .shortened)
}

private func watchDuration(_ minutes: Int) -> String {
  let hours = minutes / 60
  let remainder = minutes % 60
  if remainder == 0 {
    return String(format: String(localized: "watch.hours"), hours)
  }
  return String(format: String(localized: "watch.hours_minutes"), hours, remainder)
}
