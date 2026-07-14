import Foundation

/// A 30-second summary of accelerometer activity. The Watch layer reduces
/// raw 50 Hz samples to this form so sleep-onset estimation never needs to
/// retain or transfer raw motion data.
public struct MotionActivityEpoch: Codable, Equatable, Sendable {
  public let start: Date
  public let activity: Double
  public let sampleCount: Int

  public init(start: Date, activity: Double, sampleCount: Int) {
    self.start = start
    self.activity = max(0, activity)
    self.sampleCount = max(0, sampleCount)
  }
}

/// A conservative, motion-only observation. It is intentionally used as a
/// lower-weight input for future nights, not as a medical sleep-stage result
/// and not to move the current night's already-reserved Smart Alarm.
public struct MotionOnsetObservation: Codable, Equatable, Identifiable, Sendable {
  public var id: UUID { sessionID }

  public let sessionID: UUID
  public let sessionStartedAt: Date
  public let estimatedOnset: Date
  public let confidence: Double
  public let epochCount: Int
  public let sampleCount: Int
  public let createdAt: Date

  public init(
    sessionID: UUID,
    sessionStartedAt: Date,
    estimatedOnset: Date,
    confidence: Double,
    epochCount: Int,
    sampleCount: Int,
    createdAt: Date = Date()
  ) {
    self.sessionID = sessionID
    self.sessionStartedAt = sessionStartedAt
    self.estimatedOnset = estimatedOnset
    self.confidence = min(1, max(0, confidence))
    self.epochCount = max(0, epochCount)
    self.sampleCount = max(0, sampleCount)
    self.createdAt = createdAt
  }

  public var latency: TimeInterval {
    max(0, estimatedOnset.timeIntervalSince(sessionStartedAt))
  }
}

/// Detects the first sustained low-motion period after a Nagi plan starts.
/// Motion-only actigraphy can mistake quiet wakefulness for sleep, so this
/// detector requires a long confirmation window and caps its confidence.
public struct MotionOnsetDetector: Sendable {
  public let epochDuration: TimeInterval
  public let minimumLatency: TimeInterval
  public let maximumLatency: TimeInterval
  public let quietDuration: TimeInterval
  public let confirmationDuration: TimeInterval
  public let minimumSamplesPerEpoch: Int

  public init(
    epochDuration: TimeInterval = 30,
    minimumLatency: TimeInterval = 2 * 60,
    maximumLatency: TimeInterval = 2 * 60 * 60,
    quietDuration: TimeInterval = 15 * 60,
    confirmationDuration: TimeInterval = 5 * 60,
    minimumSamplesPerEpoch: Int = 100
  ) {
    self.epochDuration = epochDuration
    self.minimumLatency = minimumLatency
    self.maximumLatency = maximumLatency
    self.quietDuration = quietDuration
    self.confirmationDuration = confirmationDuration
    self.minimumSamplesPerEpoch = minimumSamplesPerEpoch
  }

  public func detect(
    in epochs: [MotionActivityEpoch],
    sessionID: UUID,
    sessionStartedAt: Date,
    createdAt: Date = Date()
  ) -> MotionOnsetObservation? {
    let searchStart = sessionStartedAt.addingTimeInterval(minimumLatency)
    let searchEnd = sessionStartedAt.addingTimeInterval(maximumLatency)
    let usable =
      epochs
      .filter {
        $0.start >= searchStart && $0.start <= searchEnd
          && $0.sampleCount >= minimumSamplesPerEpoch
      }
      .sorted { $0.start < $1.start }

    let quietEpochCount = Int(ceil(quietDuration / epochDuration))
    let confirmationEpochCount = Int(ceil(confirmationDuration / epochDuration))
    let windowCount = quietEpochCount + confirmationEpochCount
    guard windowCount > 0, usable.count >= windowCount else { return nil }

    let activities = usable.map(\.activity).sorted()
    let lowerQuartile = percentile(activities, fraction: 0.25)
    let upperQuartile = percentile(activities, fraction: 0.75)
    let adaptiveThreshold = lowerQuartile + (upperQuartile - lowerQuartile) * 0.25
    // Values are RMS changes in the acceleration vector, measured in G.
    // The absolute ceiling prevents a uniformly restless period from being
    // labeled as sleep merely because it is the quietest available period.
    let quietThreshold = min(0.03, max(0.008, adaptiveThreshold))

    for index in 0...(usable.count - windowCount) {
      let window = Array(usable[index..<(index + windowCount)])
      guard isContinuous(window) else { continue }

      let quietPart = window.prefix(quietEpochCount)
      let confirmationPart = window.suffix(confirmationEpochCount)
      let quietRatio = ratioBelowThreshold(quietPart, threshold: quietThreshold)
      let confirmationRatio = ratioBelowThreshold(
        confirmationPart,
        threshold: quietThreshold
      )
      let totalRatio = ratioBelowThreshold(window, threshold: quietThreshold)

      guard window[0].activity <= quietThreshold,
        quietRatio >= 0.8,
        confirmationRatio >= 0.9,
        totalRatio >= 0.85
      else {
        continue
      }

      let separation = min(
        1,
        max(0, (upperQuartile - lowerQuartile) / max(quietThreshold, 0.001))
      )
      let confidence = min(
        0.8,
        0.38 + (0.28 * totalRatio) + (0.09 * confirmationRatio) + (0.05 * separation)
      )
      return MotionOnsetObservation(
        sessionID: sessionID,
        sessionStartedAt: sessionStartedAt,
        estimatedOnset: window[0].start,
        confidence: confidence,
        epochCount: window.count,
        sampleCount: window.reduce(0) { $0 + $1.sampleCount },
        createdAt: createdAt
      )
    }

    return nil
  }

  private func isContinuous(_ epochs: [MotionActivityEpoch]) -> Bool {
    guard epochs.count > 1 else { return true }
    return zip(epochs, epochs.dropFirst()).allSatisfy { previous, next in
      let gap = next.start.timeIntervalSince(previous.start)
      return gap > 0 && gap <= epochDuration * 1.5
    }
  }

  private func ratioBelowThreshold<C: Collection>(
    _ epochs: C,
    threshold: Double
  ) -> Double where C.Element == MotionActivityEpoch {
    guard !epochs.isEmpty else { return 0 }
    let quiet = epochs.reduce(0) { $0 + ($1.activity <= threshold ? 1 : 0) }
    return Double(quiet) / Double(epochs.count)
  }

  private func percentile(_ sorted: [Double], fraction: Double) -> Double {
    guard !sorted.isEmpty else { return 0 }
    let index = Int((Double(sorted.count - 1) * fraction).rounded())
    return sorted[min(sorted.count - 1, max(0, index))]
  }
}
