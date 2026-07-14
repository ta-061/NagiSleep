import Foundation
import Testing

@testable import NagiCore

@Suite("Health interval math")
struct IntervalMathTests {
  @Test("Overlapping sources are counted once")
  func mergesOverlap() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let intervals = [
      SleepInterval(
        stage: .core, start: start, end: start.addingTimeInterval(3_600), sourceIdentifier: "a"),
      SleepInterval(
        stage: .core, start: start.addingTimeInterval(1_800), end: start.addingTimeInterval(5_400),
        sourceIdentifier: "b"),
    ]

    #expect(IntervalMath.mergedDuration(of: intervals) == 5_400)
  }
}
