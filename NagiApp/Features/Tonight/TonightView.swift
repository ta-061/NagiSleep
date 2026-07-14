import NagiCore
import SwiftUI

struct TonightView: View {
  @Environment(AppModel.self) private var model
  @State private var isStarting = false
  @State private var showsStopConfirmation = false

  var body: some View {
    NavigationStack {
      ZStack {
        NagiScreenBackground()
        ScrollView {
          LazyVStack(spacing: 18) {
            header

            if let session = model.activeSession {
              ActiveSleepCard(
                session: session,
                watchAlarmStatus: model.watchAlarmStatus,
                isWatchPrepared: model.isWatchAlarmPrepared,
                stopAction: { showsStopConfirmation = true }
              )
            } else {
              WakeWindowCard(
                plan: model.plan,
                estimate: model.onsetEstimate
              )
              PlanControlsCard()
              startSection
            }

            ReadinessCard()
          }
          .padding(.horizontal, 18)
          .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .refreshable { await model.refreshHistory() }
      }
      .toolbar(.hidden, for: .navigationBar)
      .confirmationDialog(
        String(localized: "tonight.stop_confirm_title"),
        isPresented: $showsStopConfirmation,
        titleVisibility: .visible
      ) {
        Button(String(localized: "tonight.stop"), role: .destructive) {
          Task { await model.stopActiveSession() }
        }
        Button(String(localized: "common.cancel"), role: .cancel) {}
      } message: {
        Text("tonight.stop_confirm_body")
      }
    }
  }

  private var header: some View {
    HStack(alignment: .top) {
      VStack(alignment: .leading, spacing: 5) {
        Text(Date.now.formatted(.dateTime.weekday(.wide).month().day()))
          .font(.subheadline.weight(.medium))
          .foregroundStyle(.secondary)
        Text("tonight.title")
          .font(.system(size: 34, weight: .bold, design: .rounded))
      }
      Spacer()
      Image(systemName: "moon.stars.fill")
        .font(.title2)
        .foregroundStyle(NagiTheme.sleepGradient)
        .padding(12)
        .background(.thinMaterial, in: Circle())
        .accessibilityHidden(true)
    }
    .padding(.top, 12)
  }

  private var startSection: some View {
    VStack(spacing: 12) {
      PrimaryActionButton(
        title: "tonight.start",
        systemImage: "moon.fill",
        isLoading: isStarting
      ) {
        isStarting = true
        Task {
          await model.startPhoneSession()
          isStarting = false
        }
      }

      Label(
        model.hasWatchSmartWake
          ? String(localized: "tonight.watch_hint_ready")
          : String(localized: "tonight.watch_hint_phone"),
        systemImage: model.hasWatchSmartWake ? "applewatch" : "iphone"
      )
      .font(.footnote)
      .foregroundStyle(.secondary)
      .multilineTextAlignment(.center)

      Label("tonight.sleep_focus_hint", systemImage: "moon.circle")
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }
  }
}

private struct WakeWindowCard: View {
  let plan: SleepPlan
  let estimate: SleepOnsetEstimate

  private var schedule: SmartWakeSchedule {
    plan.estimatedSchedule(sessionStartedAt: Date(), estimatedSleepLatency: estimate.latency)
  }

  var body: some View {
    VStack(spacing: 18) {
      ZStack {
        Circle()
          .stroke(Color.secondary.opacity(0.1), lineWidth: 12)
        Circle()
          .trim(from: 0.06, to: 0.94)
          .stroke(
            NagiTheme.sleepGradient,
            style: StrokeStyle(lineWidth: 12, lineCap: .round)
          )
          .rotationEffect(.degrees(90))
        Circle()
          .fill(NagiTheme.mint)
          .frame(width: 13, height: 13)
          .offset(y: -79)
          .shadow(color: NagiTheme.mint, radius: 8)

        VStack(spacing: 4) {
          Text("tonight.sleep_goal")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
          Text(SleepFormatting.duration(minutes: plan.targetSleepMinutes))
            .font(.system(size: 33, weight: .bold, design: .rounded))
          Text(String(format: String(localized: "tonight.window_value"), plan.smartWindowMinutes))
            .font(.footnote.weight(.medium))
            .foregroundStyle(NagiTheme.mint)
        }
      }
      .frame(width: 182, height: 182)
      .accessibilityElement(children: .combine)

      HStack {
        TimePoint(
          title: "tonight.estimated_onset",
          time: SleepFormatting.time(schedule.sleepOnset),
          alignment: .leading
        )
        Spacer()
        Image(systemName: "arrow.right")
          .font(.caption)
          .foregroundStyle(.tertiary)
        Spacer()
        TimePoint(
          title: "tonight.wake_range",
          time:
            "\(SleepFormatting.time(schedule.windowStart))–\(SleepFormatting.time(schedule.windowEnd))",
          alignment: .trailing
        )
      }

      if estimate.sampleCount > 0 {
        Label(
          String(format: String(localized: "tonight.learned_latency"), Int(estimate.latency / 60)),
          systemImage: "sparkles"
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }
    }
    .nagiCard()
  }
}

private struct TimePoint: View {
  let title: LocalizedStringKey
  let time: String
  let alignment: HorizontalAlignment

  var body: some View {
    VStack(alignment: alignment, spacing: 3) {
      Text(title)
        .font(.caption)
        .foregroundStyle(.secondary)
      Text(time)
        .font(.subheadline.weight(.semibold))
        .monospacedDigit()
    }
  }
}

private struct PlanControlsCard: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      Text("tonight.plan_title")
        .font(.headline)

      VStack(spacing: 8) {
        HStack {
          Label("tonight.duration", systemImage: "bed.double.fill")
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
        .accessibilityLabel(Text("tonight.duration"))
        HStack {
          Text(SleepFormatting.duration(minutes: 240))
            .font(.caption2)
            .foregroundStyle(.tertiary)
          Spacer()
          Text(SleepFormatting.duration(minutes: 720))
            .font(.caption2)
            .foregroundStyle(.tertiary)
        }
      }

      Divider()

      VStack(alignment: .leading, spacing: 10) {
        Label("tonight.smart_window", systemImage: "waveform.path.ecg")
        Picker(
          String(localized: "tonight.smart_window"),
          selection: Binding(
            get: { model.plan.smartWindowMinutes },
            set: { model.setSmartWindowMinutes($0) }
          )
        ) {
          ForEach([5, 10, 15], id: \.self) { value in
            Text(String(format: String(localized: "format.window_minutes"), value)).tag(value)
          }
        }
        .pickerStyle(.segmented)
      }
    }
    .nagiCard()
  }
}

private struct ActiveSleepCard: View {
  let session: SleepSession
  let watchAlarmStatus: WatchAlarmStatus
  let isWatchPrepared: Bool
  let stopAction: () -> Void

  var body: some View {
    VStack(spacing: 20) {
      ZStack {
        Circle()
          .fill(NagiTheme.sleepGradient.opacity(0.14))
          .frame(width: 112, height: 112)
        Image(systemName: "moon.zzz.fill")
          .font(.system(size: 46))
          .foregroundStyle(NagiTheme.sleepGradient)
          .symbolEffect(.breathe, options: .repeating)
      }

      VStack(spacing: 7) {
        Text("tonight.active_title")
          .font(.title2.bold())
        Text(
          session.usesDetectedOnset
            ? "tonight.active_detected"
            : "tonight.active_estimating"
        )
        .font(.subheadline)
        .foregroundStyle(.secondary)
      }

      HStack(spacing: 0) {
        ActiveMetric(
          title: "tonight.onset",
          value: SleepFormatting.time(session.effectiveSleepOnset)
        )
        Divider().frame(height: 38)
        ActiveMetric(
          title: "tonight.smart_wake",
          value:
            "\(SleepFormatting.time(session.schedule.windowStart))–\(SleepFormatting.time(session.schedule.windowEnd))"
        )
      }

      StatusPill(
        title: statusTitle,
        systemImage: isWatchPrepared
          ? "applewatch.radiowaves.left.and.right" : "iphone.radiowaves.left.and.right",
        tint: isWatchPrepared ? NagiTheme.mint : NagiTheme.sky
      )

      if session.origin == .phone && watchAlarmStatus == .waitingForWatch {
        Label("tonight.watch_pending", systemImage: "applewatch.radiowaves.left.and.right")
          .font(.footnote)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      }

      if session.origin == .watch {
        Label("tonight.manage_on_watch", systemImage: "applewatch")
          .font(.footnote)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      } else {
        Button(role: .destructive, action: stopAction) {
          Text("tonight.stop")
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 44)
        }
        .buttonStyle(.bordered)
        .tint(.red)
      }
    }
    .nagiCard()
  }

  private var statusTitle: String {
    if isWatchPrepared {
      return String(localized: "tonight.status_watch")
    }
    if watchAlarmStatus == .waitingForWatch {
      return String(localized: "tonight.status_watch_waiting")
    }
    if watchAlarmStatus == .failed {
      return String(localized: "tonight.status_watch_fallback")
    }
    return String(localized: "tonight.status_phone")
  }
}

private struct ActiveMetric: View {
  let title: LocalizedStringKey
  let value: String

  var body: some View {
    VStack(spacing: 4) {
      Text(title)
        .font(.caption)
        .foregroundStyle(.secondary)
      Text(value)
        .font(.subheadline.weight(.semibold))
        .monospacedDigit()
        .minimumScaleFactor(0.75)
        .lineLimit(1)
    }
    .frame(maxWidth: .infinity)
  }
}

private struct ReadinessCard: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("tonight.readiness")
          .font(.headline)
        Spacer()
        if model.healthPermission == .ready && model.alarmPermission == .ready {
          Image(systemName: "checkmark.seal.fill")
            .foregroundStyle(NagiTheme.mint)
        }
      }

      ReadinessRow(
        icon: "heart.text.square.fill",
        title: "tonight.health",
        state: model.healthPermission
      )
      ReadinessRow(
        icon: "alarm.waves.left.and.right.fill",
        title: "tonight.alarm",
        state: model.alarmPermission
      )
      WatchReadinessRow(
        icon: "applewatch",
        title: "tonight.watch",
        status: model.activeSession == nil ? model.watchConnectionText : model.watchAlarmText,
        isReady: model.activeSession == nil
          ? model.hasWatchSmartWake : model.isWatchAlarmPrepared,
        isChecking: model.watch.connectionState == .activating
      )
    }
    .nagiCard()
  }
}

private struct WatchReadinessRow: View {
  let icon: String
  let title: LocalizedStringKey
  let status: String
  let isReady: Bool
  let isChecking: Bool

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .foregroundStyle(isReady ? NagiTheme.mint : .secondary)
        .frame(width: 24)
      Text(title).font(.subheadline)
      Spacer()
      if isChecking {
        ProgressView().controlSize(.small)
      }
      Text(status)
        .font(.caption.weight(.semibold))
        .foregroundStyle(isReady ? NagiTheme.mint : .secondary)
        .multilineTextAlignment(.trailing)
    }
    .accessibilityElement(children: .combine)
  }
}

private struct ReadinessRow: View {
  let icon: String
  let title: LocalizedStringKey
  let state: AppPermissionState
  var optional = false

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .foregroundStyle(tint)
        .frame(width: 24)
      Text(title).font(.subheadline)
      Spacer()
      Text(status)
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
    }
    .accessibilityElement(children: .combine)
  }

  private var status: String {
    switch state {
    case .ready: String(localized: "permission.ready")
    case .denied: String(localized: "permission.denied")
    case .unavailable: String(localized: "permission.unavailable")
    case .notRequested:
      optional
        ? String(localized: "permission.optional")
        : String(localized: "permission.setup")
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
