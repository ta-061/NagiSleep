import Foundation

public struct SensorSnapshot: Codable, Equatable, Sendable {
  public let timestamp: Date
  /// Gravity-free acceleration RMS normalized to 0...1 by the watch layer.
  public let movement: Double
  public let heartRate: Double?

  public init(timestamp: Date, movement: Double, heartRate: Double?) {
    self.timestamp = timestamp
    self.movement = min(1, max(0, movement))
    self.heartRate = heartRate
  }
}

public enum SmartWakeReason: String, Codable, Equatable, Sendable {
  case lightSleep
  case naturalAwakening
  case windowEnded
}

public enum SmartWakePhase: String, Codable, Equatable, Sendable {
  case waitingForWindow
  case calibrating
  case observing
  case wake
}

public struct SmartWakeDecision: Codable, Equatable, Sendable {
  public let phase: SmartWakePhase
  public let lightSleepScore: Double
  public let reason: SmartWakeReason?

  public init(phase: SmartWakePhase, lightSleepScore: Double, reason: SmartWakeReason? = nil) {
    self.phase = phase
    self.lightSleepScore = min(1, max(0, lightSleepScore))
    self.reason = reason
  }
}

/// A deliberately small, explainable on-device classifier. It never claims to
/// diagnose a medical sleep stage; it only ranks moments inside the user-defined
/// wake window using movement and a change from the person's local pulse baseline.
public struct SmartWakeAnalyzer: Sendable {
  private let schedule: SmartWakeSchedule
  private var samples: [SensorSnapshot] = []
  private var heartRateBaseline: Double?
  private var consecutiveLightReadings = 0
  private var consecutiveAwakeReadings = 0

  public init(schedule: SmartWakeSchedule, heartRateBaseline: Double? = nil) {
    self.schedule = schedule
    self.heartRateBaseline = heartRateBaseline
  }

  public mutating func observe(_ sample: SensorSnapshot) -> SmartWakeDecision {
    if sample.timestamp >= schedule.windowEnd {
      return SmartWakeDecision(phase: .wake, lightSleepScore: 1, reason: .windowEnded)
    }
    guard sample.timestamp >= schedule.windowStart else {
      return SmartWakeDecision(phase: .waitingForWindow, lightSleepScore: 0)
    }

    samples.append(sample)
    let cutoff = sample.timestamp.addingTimeInterval(-90)
    samples.removeAll { $0.timestamp < cutoff }
    updateHeartRateBaseline()

    let recent = Array(samples.suffix(45))
    guard recent.count >= 20 else {
      return SmartWakeDecision(phase: .calibrating, lightSleepScore: 0)
    }

    let movementMean = recent.map(\.movement).mean
    let movementVariation = recent.map(\.movement).standardDeviation
    let movementLightness = triangularScore(value: movementMean, center: 0.14, radius: 0.16)
    let variabilityScore = min(1, movementVariation / 0.12)

    let pulseValues = recent.compactMap(\.heartRate)
    let pulseMean = pulseValues.isEmpty ? nil : pulseValues.mean
    let pulseRise: Double
    if let pulseMean, let heartRateBaseline {
      pulseRise = min(1, max(0, (pulseMean - heartRateBaseline + 2) / 12))
    } else {
      pulseRise = 0.35  // Motion remains decisive when HealthKit has no fresh pulse sample.
    }

    let score = (0.62 * movementLightness) + (0.28 * pulseRise) + (0.10 * variabilityScore)

    let immediateMovement = Array(samples.suffix(3)).map(\.movement).mean
    if immediateMovement >= 0.52 {
      consecutiveAwakeReadings += 1
    } else {
      consecutiveAwakeReadings = 0
    }
    if consecutiveAwakeReadings >= 3 {
      return SmartWakeDecision(
        phase: .wake, lightSleepScore: max(score, 0.8), reason: .naturalAwakening)
    }

    if score >= 0.62 {
      consecutiveLightReadings += 1
    } else {
      consecutiveLightReadings = 0
    }
    if consecutiveLightReadings >= 5 {
      return SmartWakeDecision(phase: .wake, lightSleepScore: score, reason: .lightSleep)
    }

    return SmartWakeDecision(phase: .observing, lightSleepScore: score)
  }

  private mutating func updateHeartRateBaseline() {
    guard heartRateBaseline == nil else { return }
    let pulse = samples.prefix(20).compactMap(\.heartRate)
    guard pulse.count >= 5 else { return }
    heartRateBaseline = pulse.mean
  }

  private func triangularScore(value: Double, center: Double, radius: Double) -> Double {
    max(0, 1 - abs(value - center) / radius)
  }
}

extension Collection where Element == Double {
  fileprivate var mean: Double {
    guard !isEmpty else { return 0 }
    return reduce(0, +) / Double(count)
  }

  fileprivate var standardDeviation: Double {
    guard count > 1 else { return 0 }
    let average = mean
    let variance = reduce(0) { $0 + pow($1 - average, 2) } / Double(count)
    return sqrt(variance)
  }
}
