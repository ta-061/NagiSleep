import Foundation
import Testing

@testable import NagiCore

@Suite("Sleep onset estimation")
struct SleepOnsetEstimatorTests {
  @Test("Falls back cleanly without history")
  func fallback() {
    let result = SleepOnsetEstimator().estimate(from: [])
    #expect(result.latency == 15 * 60)
    #expect(result.confidence == 0)
  }

  @Test("An outlier does not dominate recent typical latency")
  func robustEstimate() {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let latencies: [TimeInterval] = [12, 14, 15, 16, 13, 90].map { $0 * 60 }
    let nights = latencies.enumerated().map { index, latency in
      let inBed = base.addingTimeInterval(Double(-index) * 86_400)
      return makeNight(date: inBed, inBed: inBed, onset: inBed.addingTimeInterval(latency))
    }

    let result = SleepOnsetEstimator().estimate(from: nights)
    #expect(result.latency >= 12 * 60)
    #expect(result.latency <= 16 * 60)
    #expect(result.sampleCount == 6)
  }

  @Test("Detects a substantial asleep sample and ignores corrections")
  func detectsOnset() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let intervals = [
      SleepInterval(
        stage: .core, start: start.addingTimeInterval(5 * 60), end: start.addingTimeInterval(7 * 60)
      ),
      SleepInterval(
        stage: .core, start: start.addingTimeInterval(14 * 60),
        end: start.addingTimeInterval(45 * 60)),
    ]

    let onset = SleepOnsetEstimator().detectOnset(in: intervals, after: start)
    #expect(onset == start.addingTimeInterval(14 * 60))
  }

  @Test("Motion observations provide a lower-confidence fallback")
  func motionFallback() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let observation = MotionOnsetObservation(
      sessionID: UUID(),
      sessionStartedAt: start,
      estimatedOnset: start.addingTimeInterval(22 * 60),
      confidence: 0.75,
      epochCount: 40,
      sampleCount: 60_000,
      createdAt: start.addingTimeInterval(3 * 60 * 60)
    )

    let result = SleepOnsetEstimator().estimate(
      from: [],
      motionObservations: [observation]
    )

    #expect(result.latency > 15 * 60)
    #expect(result.latency < 22 * 60)
    #expect(result.confidence > 0)
    #expect(result.confidence < observation.confidence)
    #expect(result.sampleCount == 1)
  }

  @Test("A matching Health night supersedes its motion observation")
  func healthSupersedesMotion() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let healthOnset = start.addingTimeInterval(14 * 60)
    let night = makeNight(date: start, inBed: start, onset: healthOnset)
    let observation = MotionOnsetObservation(
      sessionID: UUID(),
      sessionStartedAt: start,
      estimatedOnset: start.addingTimeInterval(28 * 60),
      confidence: 0.8,
      epochCount: 40,
      sampleCount: 60_000,
      createdAt: start.addingTimeInterval(3 * 60 * 60)
    )

    let result = SleepOnsetEstimator().estimate(
      from: [night],
      motionObservations: [observation]
    )

    #expect(result.latency == 14 * 60)
    #expect(result.sampleCount == 1)
  }

  private func makeNight(date: Date, inBed: Date, onset: Date) -> SleepNight {
    SleepNight(
      date: date,
      inBedStart: inBed,
      sleepOnset: onset,
      wakeTime: onset.addingTimeInterval(7 * 3_600),
      timeInBed: 7.5 * 3_600,
      timeAsleep: 7 * 3_600,
      awakeDuration: 30 * 60,
      coreDuration: 4 * 3_600,
      deepDuration: 1.5 * 3_600,
      remDuration: 1.5 * 3_600
    )
  }
}
