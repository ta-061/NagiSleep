import Foundation
import Testing

@testable import NagiCore

@Suite("Motion-only sleep onset")
struct MotionOnsetDetectorTests {
  @Test("Detects sustained quiet after an awake period")
  func sustainedQuiet() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let epochs = makeEpochs(
      start: start,
      activities: Array(repeating: 0.07, count: 24)
        + Array(repeating: 0.004, count: 60)
    )

    let result = MotionOnsetDetector().detect(
      in: epochs,
      sessionID: UUID(),
      sessionStartedAt: start,
      createdAt: start.addingTimeInterval(2 * 60 * 60)
    )

    #expect(result != nil)
    #expect(result?.estimatedOnset == start.addingTimeInterval(12 * 60))
    #expect(result?.confidence ?? 1 <= 0.8)
  }

  @Test("Does not treat a brief quiet spell as sleep")
  func briefQuiet() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let epochs = makeEpochs(
      start: start,
      activities: Array(repeating: 0.07, count: 24)
        + Array(repeating: 0.004, count: 20)
        + Array(repeating: 0.07, count: 40)
    )

    let result = MotionOnsetDetector().detect(
      in: epochs,
      sessionID: UUID(),
      sessionStartedAt: start
    )

    #expect(result == nil)
  }

  @Test("Does not label uniformly restless activity as sleep")
  func uniformlyRestless() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let epochs = makeEpochs(
      start: start,
      activities: Array(repeating: 0.08, count: 120)
    )

    let result = MotionOnsetDetector().detect(
      in: epochs,
      sessionID: UUID(),
      sessionStartedAt: start
    )

    #expect(result == nil)
  }

  private func makeEpochs(
    start: Date,
    activities: [Double]
  ) -> [MotionActivityEpoch] {
    activities.enumerated().map { index, activity in
      MotionActivityEpoch(
        start: start.addingTimeInterval(Double(index) * 30),
        activity: activity,
        sampleCount: 1_500
      )
    }
  }
}
