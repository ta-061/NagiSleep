import Foundation

public struct SleepMetrics: Codable, Equatable, Sendable {
  public let averageDuration: TimeInterval
  public let averageEfficiency: Double?
  public let consistencyScore: Int
  public let sleepScore: Int
  public let nightCount: Int

  public init(nights: [SleepNight], targetSleepMinutes: Int) {
    let valid = nights.filter { $0.timeAsleep > 0 }
    nightCount = valid.count
    guard !valid.isEmpty else {
      averageDuration = 0
      averageEfficiency = nil
      consistencyScore = 0
      sleepScore = 0
      return
    }

    averageDuration = valid.map(\.timeAsleep).reduce(0, +) / Double(valid.count)
    let efficiencies = valid.compactMap(\.efficiency)
    averageEfficiency =
      efficiencies.isEmpty ? nil : efficiencies.reduce(0, +) / Double(efficiencies.count)

    let wakeMinutes = valid.compactMap { night -> Double? in
      guard let wake = night.wakeTime else { return nil }
      let components = Calendar.current.dateComponents([.hour, .minute], from: wake)
      guard let hour = components.hour, let minute = components.minute else { return nil }
      return Double(hour * 60 + minute)
    }
    let wakeDeviation = wakeMinutes.circularStandardDeviation(period: 24 * 60)
    consistencyScore = Int(max(0, min(100, 100 - (wakeDeviation / 1.2))).rounded())

    let durationTarget = Double(targetSleepMinutes * 60)
    let durationScore = min(1, averageDuration / max(1, durationTarget))
    let efficiencyScore = averageEfficiency ?? 0.75
    sleepScore = Int(
      min(100, max(0, (durationScore * 0.65 + efficiencyScore * 0.35) * 100)).rounded())
  }
}

extension Collection where Element == Double {
  fileprivate func circularStandardDeviation(period: Double) -> Double {
    guard count > 1, period > 0 else { return 0 }
    let radians = map { ($0 / period) * 2 * Double.pi }
    let meanCosine = radians.map(cos).reduce(0, +) / Double(count)
    let meanSine = radians.map(sin).reduce(0, +) / Double(count)
    let resultant = Swift.min(1, Swift.max(0.000_001, hypot(meanCosine, meanSine)))
    return sqrt(-2 * log(resultant)) * period / (2 * Double.pi)
  }
}
