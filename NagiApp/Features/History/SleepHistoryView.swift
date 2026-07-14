import Charts
import NagiCore
import SwiftUI

struct SleepHistoryView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    NavigationStack {
      ZStack {
        NagiScreenBackground()
        ScrollView {
          LazyVStack(spacing: 18) {
            if model.isLoadingHistory && model.nights.isEmpty {
              ProgressView("history.loading")
                .frame(maxWidth: .infinity, minHeight: 320)
            } else if model.nights.isEmpty {
              emptyState
            } else {
              scoreSection
              durationChart
              recentNights
            }
          }
          .padding(.horizontal, 18)
          .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .refreshable { await model.refreshHistory() }
      }
      .navigationTitle("history.title")
      .navigationBarTitleDisplayMode(.large)
    }
  }

  private var scoreSection: some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading, spacing: 3) {
          Text("history.last14")
            .font(.subheadline)
            .foregroundStyle(.secondary)
          Text("history.summary")
            .font(.title2.bold())
        }
        Spacer()
        Text("\(model.metrics.sleepScore)")
          .font(.system(size: 42, weight: .bold, design: .rounded))
          .foregroundStyle(NagiTheme.sleepGradient)
          .contentTransition(.numericText())
        Text("history.points")
          .font(.caption)
          .foregroundStyle(.secondary)
      }

      HStack(spacing: 10) {
        SummaryMetric(
          icon: "clock.fill",
          value: SleepFormatting.duration(seconds: model.metrics.averageDuration),
          title: "history.average"
        )
        SummaryMetric(
          icon: "gauge.with.dots.needle.67percent",
          value: model.metrics.averageEfficiency.map { "\(Int(($0 * 100).rounded()))%" } ?? "—",
          title: "history.efficiency"
        )
        SummaryMetric(
          icon: "calendar.badge.clock",
          value: "\(model.metrics.consistencyScore)",
          title: "history.regularity"
        )
      }
    }
    .nagiCard()
  }

  private var durationChart: some View {
    let nights = Array(model.nights.prefix(14).reversed())
    let targetHours = Double(model.plan.targetSleepMinutes) / 60

    return VStack(alignment: .leading, spacing: 14) {
      HStack {
        VStack(alignment: .leading, spacing: 3) {
          Text("history.duration_chart")
            .font(.headline)
          Text("history.duration_chart_body")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        Spacer()
        StatusPill(
          title: SleepFormatting.duration(minutes: model.plan.targetSleepMinutes),
          systemImage: "target",
          tint: NagiTheme.mint
        )
      }

      Chart(nights) { night in
        BarMark(
          x: .value("Date", night.date, unit: .day),
          y: .value("Hours", night.timeAsleep / 3_600)
        )
        .foregroundStyle(
          night.timeAsleep / 3_600 >= targetHours
            ? AnyShapeStyle(NagiTheme.mint)
            : AnyShapeStyle(NagiTheme.sleepGradient)
        )
        .clipShape(RoundedRectangle(cornerRadius: 4))

        RuleMark(y: .value("Target", targetHours))
          .foregroundStyle(.secondary.opacity(0.45))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
      }
      .chartYAxis {
        AxisMarks(position: .leading, values: .stride(by: 2)) { value in
          AxisGridLine().foregroundStyle(.secondary.opacity(0.12))
          AxisValueLabel {
            if let hours = value.as(Double.self) {
              Text(String(format: String(localized: "format.chart_hours"), Int(hours)))
            }
          }
        }
      }
      .chartXAxis {
        AxisMarks(values: .automatic(desiredCount: 5)) { value in
          AxisValueLabel(format: .dateTime.weekday(.narrow))
        }
      }
      .chartYScale(domain: 0...max(10, targetHours + 1))
      .frame(height: 220)
      .accessibilityLabel(Text("history.duration_chart_accessibility"))
    }
    .nagiCard()
  }

  private var recentNights: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("history.recent")
        .font(.headline)
        .padding(.bottom, 8)

      ForEach(model.nights.prefix(14)) { night in
        NightRow(night: night)
        if night.id != model.nights.prefix(14).last?.id {
          Divider().padding(.leading, 46)
        }
      }
    }
    .nagiCard()
  }

  private var emptyState: some View {
    VStack(spacing: 20) {
      Spacer(minLength: 70)
      ZStack {
        Circle()
          .fill(NagiTheme.sleepGradient.opacity(0.13))
          .frame(width: 116, height: 116)
        Image(systemName: "bed.double.fill")
          .font(.system(size: 45))
          .foregroundStyle(NagiTheme.sleepGradient)
      }
      Text("history.empty_title")
        .font(.title2.bold())
      Text("history.empty_body")
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .lineSpacing(3)

      Button("history.go_tonight") {
        model.selectedTab = 0
      }
      .buttonStyle(.borderedProminent)
      .tint(NagiTheme.mint)
      Spacer()
    }
    .padding(.horizontal, 28)
  }
}

private struct SummaryMetric: View {
  let icon: String
  let value: String
  let title: LocalizedStringKey

  var body: some View {
    VStack(spacing: 7) {
      Image(systemName: icon)
        .font(.caption)
        .foregroundStyle(NagiTheme.mint)
      Text(value)
        .font(.subheadline.bold())
        .minimumScaleFactor(0.7)
        .lineLimit(1)
      Text(title)
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 12)
    .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
    .accessibilityElement(children: .combine)
  }
}

private struct NightRow: View {
  let night: SleepNight

  var body: some View {
    HStack(spacing: 13) {
      VStack(spacing: 2) {
        Text(night.date.formatted(.dateTime.day()))
          .font(.headline)
        Text(night.date.formatted(.dateTime.weekday(.narrow)))
          .font(.caption2)
          .foregroundStyle(.secondary)
      }
      .frame(width: 32)

      VStack(alignment: .leading, spacing: 7) {
        HStack {
          Text(SleepFormatting.duration(seconds: night.timeAsleep))
            .font(.subheadline.weight(.semibold))
          Spacer()
          if let onset = night.sleepOnset, let wake = night.wakeTime {
            Text("\(SleepFormatting.time(onset))–\(SleepFormatting.time(wake))")
              .font(.caption)
              .foregroundStyle(.secondary)
              .monospacedDigit()
          }
        }
        SleepStageBar(night: night)
      }
    }
    .padding(.vertical, 9)
    .accessibilityElement(children: .combine)
  }
}

private struct SleepStageBar: View {
  let night: SleepNight

  var body: some View {
    GeometryReader { proxy in
      let total = max(1, night.coreDuration + night.deepDuration + night.remDuration)
      HStack(spacing: 2) {
        stage(width: proxy.size.width * night.coreDuration / total, color: NagiTheme.sky)
        stage(width: proxy.size.width * night.deepDuration / total, color: NagiTheme.lavender)
        stage(width: proxy.size.width * night.remDuration / total, color: NagiTheme.mint)
      }
      .clipShape(Capsule())
    }
    .frame(height: 7)
    .accessibilityHidden(true)
  }

  private func stage(width: CGFloat, color: Color) -> some View {
    Rectangle()
      .fill(color)
      .frame(width: max(0, width))
  }
}
