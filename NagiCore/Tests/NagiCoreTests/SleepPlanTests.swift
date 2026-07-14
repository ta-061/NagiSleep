import Foundation
import Testing

@testable import NagiCore

@Suite("Sleep planning")
struct SleepPlanTests {
  @Test("Seven hours produces a symmetric ten-minute wake window")
  func exactSchedule() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
    let onset = try #require(
      calendar.date(from: DateComponents(year: 2026, month: 7, day: 13, hour: 23)))

    let schedule = SleepPlan(targetSleepMinutes: 420, smartWindowMinutes: 10).schedule(
      sleepOnset: onset)

    #expect(calendar.component(.hour, from: schedule.targetWake) == 6)
    #expect(calendar.component(.minute, from: schedule.windowStart) == 50)
    #expect(calendar.component(.minute, from: schedule.windowEnd) == 10)
    #expect(schedule.monitoringDuration == 20 * 60)
  }

  @Test("Unsupported preferences are safely clamped")
  func clampsPreferences() {
    let plan = SleepPlan(targetSleepMinutes: 60, smartWindowMinutes: 99)
    #expect(plan.targetSleepMinutes == 240)
    #expect(plan.smartWindowMinutes == 15)

    let tooNarrow = SleepPlan(targetSleepMinutes: 420, smartWindowMinutes: 0)
    #expect(tooNarrow.smartWindowMinutes == 5)
  }

  @Test("A confirmed onset moves every wake boundary together")
  func confirmedOnsetReplansSession() {
    let started = Date(timeIntervalSince1970: 1_700_000_000)
    let detected = started.addingTimeInterval(22 * 60)
    var session = SleepSession(
      startedAt: started,
      plan: SleepPlan(targetSleepMinutes: 420, smartWindowMinutes: 10),
      estimatedSleepLatency: 10 * 60,
      origin: .watch
    )

    session.applyDetectedSleepOnset(detected)

    #expect(session.detectedSleepOnset == detected)
    #expect(session.schedule.targetWake == detected.addingTimeInterval(7 * 3_600))
    #expect(
      session.schedule.windowStart == session.schedule.targetWake.addingTimeInterval(-10 * 60))
    #expect(session.schedule.windowEnd == session.schedule.targetWake.addingTimeInterval(10 * 60))
  }
}
