@preconcurrency import CoreMotion
import Foundation
import NagiCore

/// Persisted bookkeeping for the system-managed accelerometer recording.
/// Only 30-second activity summaries are retained by Nagi; raw samples stay
/// in Core Motion's short-lived store and are discarded after aggregation.
struct WatchMotionRecordingState: Codable, Equatable, Sendable {
  let sessionID: UUID
  let sessionStartedAt: Date
  let recordingStartedAt: Date
  let recordingEndsAt: Date
  var processedThrough: Date
  var epochs: [MotionActivityEpoch]
  var finished: Bool
}

struct WatchMotionProcessingResult: Sendable {
  let state: WatchMotionRecordingState
  let observation: MotionOnsetObservation?
}

/// Asks Core Motion to record while Nagi is suspended, for at most the first
/// two hours after a plan starts. Processing happens later on a serial queue,
/// never during the middle of the night.
final class WatchSleepOnsetRecorder: @unchecked Sendable {
  static let maximumRecordingDuration: TimeInterval = 2 * 60 * 60

  private let recorder = CMSensorRecorder()
  private let detector = MotionOnsetDetector()
  private let epochDuration: TimeInterval = 30
  private let availabilityDelay: TimeInterval = 4 * 60
  private let queue = DispatchQueue(
    label: "app.nagi.sleep-onset-recorder",
    qos: .utility
  )

  func beginRecording(
    for session: SleepSession,
    now: Date = Date()
  ) throws -> WatchMotionRecordingState {
    guard CMSensorRecorder.isAccelerometerRecordingAvailable() else {
      throw WatchSleepOnsetRecorderError.unavailable
    }
    switch CMSensorRecorder.authorizationStatus() {
    case .denied, .restricted:
      throw WatchSleepOnsetRecorderError.denied
    case .authorized, .notDetermined:
      break
    @unknown default:
      break
    }

    let latestEnd = session.startedAt.addingTimeInterval(Self.maximumRecordingDuration)
    let duration = latestEnd.timeIntervalSince(now)
    // The detector needs 15 quiet minutes plus a five-minute confirmation.
    guard duration >= 22 * 60 else {
      throw WatchSleepOnsetRecorderError.insufficientTime
    }

    let recordedDuration = floor(duration / epochDuration) * epochDuration
    let recordingEndsAt = now.addingTimeInterval(recordedDuration)
    recorder.recordAccelerometer(forDuration: recordedDuration)
    return WatchMotionRecordingState(
      sessionID: session.id,
      sessionStartedAt: session.startedAt,
      recordingStartedAt: now,
      recordingEndsAt: recordingEndsAt,
      processedThrough: now,
      epochs: [],
      finished: false
    )
  }

  func process(
    _ original: WatchMotionRecordingState,
    now: Date = Date()
  ) async -> WatchMotionProcessingResult {
    guard !original.finished else {
      return WatchMotionProcessingResult(
        state: original,
        observation: detector.detect(
          in: original.epochs,
          sessionID: original.sessionID,
          sessionStartedAt: original.sessionStartedAt,
          createdAt: now
        )
      )
    }

    var state = original
    let availableEnd = min(
      state.recordingEndsAt,
      now.addingTimeInterval(-availabilityDelay)
    )
    let completedEpochs = floor(
      availableEnd.timeIntervalSince(state.recordingStartedAt) / epochDuration
    )
    let queryEnd = state.recordingStartedAt.addingTimeInterval(
      max(0, completedEpochs) * epochDuration
    )

    if queryEnd > state.processedThrough {
      let newEpochs = await loadEpochs(
        from: state.processedThrough,
        to: queryEnd,
        recordingStartedAt: state.recordingStartedAt
      )
      if let newEpochs {
        var byStart: [Date: MotionActivityEpoch] = [:]
        for epoch in state.epochs { byStart[epoch.start] = epoch }
        for epoch in newEpochs { byStart[epoch.start] = epoch }
        state.epochs = byStart.values.sorted { $0.start < $1.start }
        state.processedThrough = queryEnd
      }
    }

    if state.processedThrough >= state.recordingEndsAt.addingTimeInterval(-0.5),
      now >= state.recordingEndsAt.addingTimeInterval(availabilityDelay)
    {
      state.finished = true
    } else if now >= state.recordingEndsAt.addingTimeInterval(3 * 24 * 60 * 60) {
      // Core Motion retains recorded samples for at most three days. Stop
      // retrying if the Watch app was not opened within that period.
      state.finished = true
    }

    let observation = detector.detect(
      in: state.epochs,
      sessionID: state.sessionID,
      sessionStartedAt: state.sessionStartedAt,
      createdAt: now
    )
    return WatchMotionProcessingResult(state: state, observation: observation)
  }

  private func loadEpochs(
    from start: Date,
    to end: Date,
    recordingStartedAt: Date
  ) async -> [MotionActivityEpoch]? {
    await withCheckedContinuation { continuation in
      queue.async { [self] in
        continuation.resume(
          returning: loadEpochsSynchronously(
            from: start,
            to: end,
            recordingStartedAt: recordingStartedAt
          )
        )
      }
    }
  }

  private func loadEpochsSynchronously(
    from start: Date,
    to end: Date,
    recordingStartedAt: Date
  ) -> [MotionActivityEpoch]? {
    guard let list = recorder.accelerometerData(from: start, to: end) else {
      return nil
    }

    struct Accumulator {
      var squaredDeltaSum = 0.0
      var sampleCount = 0

      mutating func add(squaredDelta: Double) {
        squaredDeltaSum += squaredDelta
        sampleCount += 1
      }
    }

    var accumulatorsByBatch: [UInt64: [Int: Accumulator]] = [:]
    var previousByBatch: [UInt64: (date: Date, x: Double, y: Double, z: Double)] = [:]
    var iterator = NSFastEnumerationIterator(list)
    while let element = iterator.next() {
      guard let sample = element as? CMRecordedAccelerometerData else { continue }
      let batchID = sample.identifier
      let date = sample.startDate
      guard date >= start, date < end else { continue }
      let acceleration = sample.acceleration
      let bucket = Int(
        floor(date.timeIntervalSince(recordingStartedAt) / epochDuration)
      )
      guard bucket >= 0 else { continue }

      if let previous = previousByBatch[batchID] {
        let gap = date.timeIntervalSince(previous.date)
        if gap > 0, gap <= 1 {
          let dx = acceleration.x - previous.x
          let dy = acceleration.y - previous.y
          let dz = acceleration.z - previous.z
          accumulatorsByBatch[batchID, default: [:]][bucket, default: Accumulator()].add(
            squaredDelta: dx * dx + dy * dy + dz * dz
          )
        }
      }
      previousByBatch[batchID] = (date, acceleration.x, acceleration.y, acceleration.z)
    }

    // Repeated starts can leave Core Motion batches overlapping because
    // CMSensorRecorder has no cancellation API. Keep one best-covered batch
    // per epoch; this removes duplicates without losing non-overlapping
    // system batches from the same recording.
    var selectedByBucket: [Int: (batchID: UInt64, accumulator: Accumulator)] = [:]
    for (batchID, accumulators) in accumulatorsByBatch {
      for (bucket, accumulator) in accumulators {
        guard let existing = selectedByBucket[bucket] else {
          selectedByBucket[bucket] = (batchID, accumulator)
          continue
        }
        if accumulator.sampleCount > existing.accumulator.sampleCount
          || (accumulator.sampleCount == existing.accumulator.sampleCount
            && batchID > existing.batchID)
        {
          selectedByBucket[bucket] = (batchID, accumulator)
        }
      }
    }

    return selectedByBucket.map { bucket, selected in
      let accumulator = selected.accumulator
      let activity = sqrt(
        accumulator.squaredDeltaSum / Double(max(1, accumulator.sampleCount))
      )
      return MotionActivityEpoch(
        start: recordingStartedAt.addingTimeInterval(
          Double(bucket) * epochDuration
        ),
        activity: activity,
        sampleCount: accumulator.sampleCount
      )
    }
    .sorted { $0.start < $1.start }
  }
}

private enum WatchSleepOnsetRecorderError: Error {
  case unavailable
  case denied
  case insufficientTime
}
