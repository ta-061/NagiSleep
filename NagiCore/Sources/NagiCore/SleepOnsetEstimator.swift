import Foundation

public struct SleepOnsetEstimate: Codable, Equatable, Sendable {
  public let latency: TimeInterval
  public let confidence: Double
  public let sampleCount: Int

  public init(latency: TimeInterval, confidence: Double, sampleCount: Int) {
    self.latency = latency
    self.confidence = min(1, max(0, confidence))
    self.sampleCount = max(0, sampleCount)
  }
}

public struct SleepOnsetEstimator: Sendable {
  public let fallbackLatency: TimeInterval
  public let minimumLatency: TimeInterval
  public let maximumLatency: TimeInterval

  public init(
    fallbackLatency: TimeInterval = 15 * 60,
    minimumLatency: TimeInterval = 2 * 60,
    maximumLatency: TimeInterval = 45 * 60
  ) {
    self.fallbackLatency = fallbackLatency
    self.minimumLatency = minimumLatency
    self.maximumLatency = maximumLatency
  }

  /// Uses a weighted median so one restless night cannot move the next alarm
  /// dramatically. Recent nights carry more weight than older nights.
  public func estimate(
    from nights: [SleepNight],
    motionObservations: [MotionOnsetObservation] = []
  ) -> SleepOnsetEstimate {
    let healthSamples =
      nights
      .sorted { $0.date > $1.date }
      .prefix(21)
      .compactMap { night -> (date: Date, value: TimeInterval, weight: Double)? in
        guard let inBed = night.inBedStart, let onset = night.sleepOnset else { return nil }
        let latency = onset.timeIntervalSince(inBed)
        guard latency >= 0, latency <= 2 * 60 * 60 else { return nil }
        return (night.date, min(maximumLatency, max(minimumLatency, latency)), 1)
      }

    let unmatchedMotion =
      motionObservations
      .filter { observation in
        observation.confidence >= 0.35 && observation.latency <= 2 * 60 * 60
          && !nights.contains { night in
            guard let onset = night.sleepOnset else { return false }
            return onset >= observation.sessionStartedAt.addingTimeInterval(-5 * 60)
              && onset <= observation.sessionStartedAt.addingTimeInterval(4 * 60 * 60)
          }
      }
      .sorted { $0.createdAt > $1.createdAt }
      .prefix(21)
      .map { observation in
        let reliability = 0.4 * observation.confidence
        let observedLatency = min(
          maximumLatency,
          max(minimumLatency, observation.latency)
        )
        return (
          date: observation.createdAt,
          value: fallbackLatency + (observedLatency - fallbackLatency) * reliability,
          weight: reliability
        )
      }

    let combined =
      (healthSamples + unmatchedMotion)
      .sorted { $0.date > $1.date }
      .prefix(21)
      .enumerated()
      .map { index, sample in
        (value: sample.value, weight: sample.weight * pow(0.9, Double(index)))
      }

    guard !combined.isEmpty else {
      return SleepOnsetEstimate(latency: fallbackLatency, confidence: 0, sampleCount: 0)
    }

    let sorted = combined.sorted { $0.value < $1.value }
    let halfWeight = sorted.reduce(0) { $0 + $1.weight } / 2
    var cumulative = 0.0
    let median =
      sorted.first { item in
        cumulative += item.weight
        return cumulative >= halfWeight
      }?.value ?? fallbackLatency

    return SleepOnsetEstimate(
      latency: median,
      confidence: min(1, combined.reduce(0) { $0 + $1.weight } / 7),
      sampleCount: combined.count
    )
  }

  /// Finds a credible asleep interval after the user begins a Nagi session.
  /// Tiny samples are ignored because third-party writers sometimes emit
  /// short corrections that should not shift a wake alarm by hours.
  public func detectOnset(
    in intervals: [SleepInterval],
    after sessionStart: Date,
    minimumAsleepDuration: TimeInterval = 5 * 60
  ) -> Date? {
    let searchStart = sessionStart.addingTimeInterval(-5 * 60)
    let searchEnd = sessionStart.addingTimeInterval(2 * 60 * 60)

    return
      intervals
      .filter {
        $0.stage.isAsleep && $0.start >= searchStart && $0.start <= searchEnd
          && $0.duration >= minimumAsleepDuration
      }
      .map(\.start)
      .min()
  }
}
