import Foundation
import Testing

@testable import NagiCore

@Suite("Smart wake analysis")
struct SmartWakeAnalyzerTests {
  @Test("Sustained light-sleep signals wake inside the window")
  func lightSleepWake() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let schedule = SmartWakeSchedule(
      sleepOnset: start.addingTimeInterval(-7 * 3_600),
      targetWake: start.addingTimeInterval(10 * 60),
      windowStart: start,
      windowEnd: start.addingTimeInterval(20 * 60)
    )
    var analyzer = SmartWakeAnalyzer(schedule: schedule, heartRateBaseline: 52)
    var decision = SmartWakeDecision(phase: .calibrating, lightSleepScore: 0)

    for second in 0..<40 {
      let movement = 0.12 + Double(second % 4) * 0.015
      decision = analyzer.observe(
        SensorSnapshot(
          timestamp: start.addingTimeInterval(Double(second)),
          movement: movement,
          heartRate: 61
        )
      )
    }

    #expect(decision.phase == .wake)
    #expect(decision.reason == .lightSleep)
  }

  @Test("Deep, still signals continue observing")
  func deepSleepWaits() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let schedule = SmartWakeSchedule(
      sleepOnset: start.addingTimeInterval(-7 * 3_600),
      targetWake: start.addingTimeInterval(10 * 60),
      windowStart: start,
      windowEnd: start.addingTimeInterval(20 * 60)
    )
    var analyzer = SmartWakeAnalyzer(schedule: schedule, heartRateBaseline: 55)
    var decision = SmartWakeDecision(phase: .calibrating, lightSleepScore: 0)

    for second in 0..<60 {
      decision = analyzer.observe(
        SensorSnapshot(
          timestamp: start.addingTimeInterval(Double(second)),
          movement: 0.01,
          heartRate: 49
        )
      )
    }

    #expect(decision.phase == .observing)
    #expect(decision.reason == nil)
  }

  @Test("The hard boundary always wakes the user")
  func hardStop() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let schedule = SmartWakeSchedule(
      sleepOnset: start.addingTimeInterval(-7 * 3_600),
      targetWake: start,
      windowStart: start.addingTimeInterval(-10 * 60),
      windowEnd: start.addingTimeInterval(10 * 60)
    )
    var analyzer = SmartWakeAnalyzer(schedule: schedule)

    let decision = analyzer.observe(
      SensorSnapshot(timestamp: schedule.windowEnd, movement: 0, heartRate: nil)
    )

    #expect(decision.phase == .wake)
    #expect(decision.reason == .windowEnded)
  }

  @Test("Clear waking movement triggers without waiting for the hard stop")
  func naturalAwakening() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let schedule = SmartWakeSchedule(
      sleepOnset: start.addingTimeInterval(-7 * 3_600),
      targetWake: start.addingTimeInterval(10 * 60),
      windowStart: start,
      windowEnd: start.addingTimeInterval(20 * 60)
    )
    var analyzer = SmartWakeAnalyzer(schedule: schedule, heartRateBaseline: 52)
    var decision = SmartWakeDecision(phase: .calibrating, lightSleepScore: 0)

    for second in 0..<25 {
      decision = analyzer.observe(
        SensorSnapshot(
          timestamp: start.addingTimeInterval(Double(second)),
          movement: second >= 20 ? 0.72 : 0.03,
          heartRate: 58
        )
      )
    }

    #expect(decision.phase == .wake)
    #expect(decision.reason == .naturalAwakening)
  }
}
