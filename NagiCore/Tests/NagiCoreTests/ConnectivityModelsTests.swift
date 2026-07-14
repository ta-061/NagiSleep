import Foundation
import Testing

@testable import NagiCore

@Suite("Device sync payloads")
struct ConnectivityModelsTests {
  @Test("Cancellation markers survive transport")
  func cancellationRoundTrip() throws {
    let cancelledID = UUID()
    let requestedID = UUID()
    let planModifiedAt = Date(timeIntervalSince1970: 1_700_000_000)
    let payload = WatchSyncPayload(
      plan: .recommended,
      activeSession: nil,
      estimatedSleepLatency: 12 * 60,
      planModifiedAt: planModifiedAt,
      cancelledSessionID: cancelledID,
      requestedSmartAlarmSessionID: requestedID
    )
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    encoder.dateEncodingStrategy = .iso8601
    decoder.dateDecodingStrategy = .iso8601

    let decoded = try decoder.decode(
      WatchSyncPayload.self,
      from: encoder.encode(payload)
    )

    #expect(decoded.cancelledSessionID == cancelledID)
    #expect(decoded.requestedSmartAlarmSessionID == requestedID)
    #expect(decoded.planModifiedAt == planModifiedAt)
  }

  @Test("Payloads from the previous schema remain readable")
  func legacyPayloadCompatibility() throws {
    let legacy = LegacyWatchSyncPayload(
      plan: .recommended,
      activeSession: nil,
      estimatedSleepLatency: 15 * 60,
      sentAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    encoder.dateEncodingStrategy = .iso8601
    decoder.dateDecodingStrategy = .iso8601

    let decoded = try decoder.decode(
      WatchSyncPayload.self,
      from: encoder.encode(legacy)
    )

    #expect(decoded.cancelledSessionID == nil)
    #expect(decoded.requestedSmartAlarmSessionID == nil)
    #expect(decoded.plan == .recommended)
  }

  @Test("Watch acknowledgements carry durable alarm state")
  func alarmAcknowledgementRoundTrip() throws {
    let session = SleepSession(
      startedAt: Date(timeIntervalSince1970: 1_700_000_000),
      plan: .recommended,
      estimatedSleepLatency: 12 * 60,
      origin: .watch
    )
    let event = WatchEvent(
      kind: .smartAlarmReady,
      session: session,
      plan: .recommended,
      planModifiedAt: Date(timeIntervalSince1970: 1_699_999_000),
      alarmStatus: .scheduled
    )
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    encoder.dateEncodingStrategy = .iso8601
    decoder.dateDecodingStrategy = .iso8601

    let decoded = try decoder.decode(WatchEvent.self, from: encoder.encode(event))

    #expect(decoded.kind == .smartAlarmReady)
    #expect(decoded.session?.id == session.id)
    #expect(decoded.alarmStatus == .scheduled)
  }

  @Test("Motion onset observations survive transport")
  func motionOnsetRoundTrip() throws {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let observation = MotionOnsetObservation(
      sessionID: UUID(),
      sessionStartedAt: start,
      estimatedOnset: start.addingTimeInterval(18 * 60),
      confidence: 0.7,
      epochCount: 40,
      sampleCount: 60_000,
      createdAt: start.addingTimeInterval(2 * 60 * 60)
    )
    let event = WatchEvent(
      kind: .motionOnsetEstimated,
      session: nil,
      onsetObservation: observation
    )
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    encoder.dateEncodingStrategy = .iso8601
    decoder.dateDecodingStrategy = .iso8601

    let decoded = try decoder.decode(WatchEvent.self, from: encoder.encode(event))

    #expect(decoded.kind == .motionOnsetEstimated)
    #expect(decoded.onsetObservation == observation)
  }

  @Test("Events from the previous schema remain readable")
  func legacyEventCompatibility() throws {
    let legacy = LegacyWatchEvent(
      kind: .sessionStarted,
      session: nil,
      plan: .recommended,
      createdAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    encoder.dateEncodingStrategy = .iso8601
    decoder.dateDecodingStrategy = .iso8601

    let decoded = try decoder.decode(WatchEvent.self, from: encoder.encode(legacy))

    #expect(decoded.kind == .sessionStarted)
    #expect(decoded.alarmStatus == nil)
    #expect(decoded.onsetObservation == nil)
    #expect(decoded.message == nil)
  }
}

private struct LegacyWatchSyncPayload: Encodable {
  let plan: SleepPlan
  let activeSession: SleepSession?
  let estimatedSleepLatency: TimeInterval
  let sentAt: Date
}

private struct LegacyWatchEvent: Encodable {
  let kind: WatchEvent.Kind
  let session: SleepSession?
  let plan: SleepPlan?
  let createdAt: Date
}
