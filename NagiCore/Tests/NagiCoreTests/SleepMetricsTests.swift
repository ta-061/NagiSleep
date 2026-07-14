import Foundation
import Testing

@testable import NagiCore

@Suite("Sleep metrics")
struct SleepMetricsTests {
  @Test("A consistent on-target week produces strong wellness metrics")
  func consistentWeek() {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let nights = (0..<7).map { index in
      let wake = base.addingTimeInterval(Double(index) * 86_400)
      return SleepNight(
        date: wake,
        inBedStart: wake.addingTimeInterval(-7.5 * 3_600),
        sleepOnset: wake.addingTimeInterval(-7 * 3_600),
        wakeTime: wake,
        timeInBed: 7.5 * 3_600,
        timeAsleep: 7 * 3_600,
        awakeDuration: 30 * 60,
        coreDuration: 4 * 3_600,
        deepDuration: 1.5 * 3_600,
        remDuration: 1.5 * 3_600
      )
    }

    let metrics = SleepMetrics(nights: nights, targetSleepMinutes: 420)

    #expect(metrics.nightCount == 7)
    #expect(metrics.averageDuration == 7 * 3_600)
    #expect(metrics.consistencyScore == 100)
    #expect(metrics.sleepScore >= 95)
  }

  @Test("Wake times around midnight are treated as neighbors")
  func midnightConsistency() {
    let calendar = Calendar(identifier: .gregorian)
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let wakeTimes = [(23, 55), (0, 5), (0, 0)]
    let nights = wakeTimes.enumerated().map { index, time in
      let day = calendar.date(byAdding: .day, value: index, to: base) ?? base
      let wake =
        calendar.date(
          bySettingHour: time.0,
          minute: time.1,
          second: 0,
          of: day
        ) ?? day
      return SleepNight(
        date: wake,
        inBedStart: wake.addingTimeInterval(-7.5 * 3_600),
        sleepOnset: wake.addingTimeInterval(-7 * 3_600),
        wakeTime: wake,
        timeInBed: 7.5 * 3_600,
        timeAsleep: 7 * 3_600,
        awakeDuration: 30 * 60,
        coreDuration: 4 * 3_600,
        deepDuration: 1.5 * 3_600,
        remDuration: 1.5 * 3_600
      )
    }

    let metrics = SleepMetrics(nights: nights, targetSleepMinutes: 420)

    #expect(metrics.consistencyScore >= 90)
  }
}
