import XCTest
@testable import TopadroiSDK

final class TopadroiCoreTests: XCTestCase {

    // MARK: - buildUserData

    func testBuildUserData_includesAnonIdAlways() {
        let ud = TopadroiCore.buildUserData(
            traits: TopadroiTraits(), consent: TopadroiConsent(),
            appScopedId: "anon-1", idfv: nil, idfa: nil
        )
        XCTAssertEqual(ud["anon_id"] as? String, "anon-1")
    }

    func testBuildUserData_mapsTraits() {
        let ud = TopadroiCore.buildUserData(
            traits: TopadroiTraits(email: "a@b.com", phone: "+15555550123", externalId: "crm1"),
            consent: TopadroiConsent(), appScopedId: "x", idfv: nil, idfa: nil
        )
        XCTAssertEqual(ud["em"] as? String, "a@b.com")
        XCTAssertEqual(ud["ph"] as? String, "+15555550123")
        XCTAssertEqual(ud["external_id"] as? String, "crm1")
    }

    func testBuildUserData_idfaOnlyWhenConsentGranted() {
        let denied = TopadroiCore.buildUserData(
            traits: TopadroiTraits(), consent: TopadroiConsent(adTracking: false),
            appScopedId: "x", idfv: "IDFV-1", idfa: "IDFA-1"
        )
        XCTAssertNil(denied["idfa"], "ATT 未授權不得帶 idfa")
        XCTAssertEqual(denied["idfv"] as? String, "IDFV-1", "idfv 不受 ad tracking 影響")

        let granted = TopadroiCore.buildUserData(
            traits: TopadroiTraits(), consent: TopadroiConsent(adTracking: true),
            appScopedId: "x", idfv: "IDFV-1", idfa: "IDFA-1"
        )
        XCTAssertEqual(granted["idfa"] as? String, "IDFA-1")
    }

    func testBuildUserData_emptyIdfaNotIncluded() {
        let ud = TopadroiCore.buildUserData(
            traits: TopadroiTraits(), consent: TopadroiConsent(adTracking: true),
            appScopedId: "x", idfv: "", idfa: ""
        )
        XCTAssertNil(ud["idfa"])
        XCTAssertNil(ud["idfv"])
    }

    // MARK: - buildEvent

    func testBuildEvent_shapeMatchesBackendSchema() {
        let ev = TopadroiCore.buildEvent(
            site: "site_abc", eventName: "Purchase", eventId: "evt-1", eventTime: 1_715_000_000,
            properties: ["value": 9.99, "currency": "USD"],
            userData: ["anon_id": "x"], appMetadata: ["platform": "ios"],
            consent: TopadroiConsent(adTracking: true, analytics: false)
        )
        XCTAssertEqual(ev["site_id"] as? String, "site_abc")
        XCTAssertEqual(ev["event_name"] as? String, "Purchase")
        XCTAssertEqual(ev["event_id"] as? String, "evt-1")
        XCTAssertEqual(ev["event_time"] as? Int, 1_715_000_000)
        XCTAssertEqual((ev["event_data"] as? [String: Any])?["currency"] as? String, "USD")
        XCTAssertEqual((ev["app_metadata"] as? [String: Any])?["platform"] as? String, "ios")
        let consent = ev["consent"] as? [String: Any]
        XCTAssertEqual(consent?["ad_tracking"] as? Bool, true)
        XCTAssertEqual(consent?["analytics"] as? Bool, false)
    }

    func testBuildEvent_isJSONSerializable() {
        let ev = TopadroiCore.buildEvent(
            site: "s", eventName: "AppOpen", eventId: "e", eventTime: 1,
            properties: [:], userData: ["anon_id": "x"], appMetadata: [:], consent: TopadroiConsent()
        )
        XCTAssertNoThrow(try JSONSerialization.data(withJSONObject: ["events": [ev]]))
    }

    // MARK: - EventQueue

    func testQueue_enqueueAndCount() {
        let q = EventQueue(maxQueue: 100)
        q.enqueue(["event_id": "1"])
        q.enqueue(["event_id": "2"])
        XCTAssertEqual(q.count, 2)
    }

    func testQueue_evictsOldestOverMax() {
        let q = EventQueue(maxQueue: 2)
        q.enqueue(["event_id": "1"])
        q.enqueue(["event_id": "2"])
        let evicted = q.enqueue(["event_id": "3"])
        XCTAssertTrue(evicted)
        XCTAssertEqual(q.count, 2)
        XCTAssertEqual(q.events.first?["event_id"] as? String, "2", "最舊的 1 被丟棄")
    }

    func testQueue_removeByIdsAfterFlush() {
        let q = EventQueue()
        ["1", "2", "3"].forEach { q.enqueue(["event_id": $0]) }
        q.removeByIds(["1", "3"])
        XCTAssertEqual(q.count, 1)
        XCTAssertEqual(q.events.first?["event_id"] as? String, "2")
    }

    func testQueue_headDoesNotMutate() {
        let q = EventQueue()
        ["1", "2", "3"].forEach { q.enqueue(["event_id": $0]) }
        let head = q.head(2)
        XCTAssertEqual(head.count, 2)
        XCTAssertEqual(q.count, 3, "head 只讀不移除")
    }

    // MARK: - RetryPolicy（指數退避）

    func testRetryPolicy_noFailureUsesBaseInterval() {
        XCTAssertEqual(RetryPolicy.nextDelaySeconds(failureCount: 0), 30)
        XCTAssertEqual(RetryPolicy.nextDelaySeconds(failureCount: -5), 30, "負數視同無失敗")
    }

    func testRetryPolicy_exponentialBackoff() {
        XCTAssertEqual(RetryPolicy.nextDelaySeconds(failureCount: 1), 30)
        XCTAssertEqual(RetryPolicy.nextDelaySeconds(failureCount: 2), 60)
        XCTAssertEqual(RetryPolicy.nextDelaySeconds(failureCount: 3), 120)
        XCTAssertEqual(RetryPolicy.nextDelaySeconds(failureCount: 4), 240)
    }

    func testRetryPolicy_capsAtMax() {
        XCTAssertEqual(RetryPolicy.nextDelaySeconds(failureCount: 8), 3600, "30*2^7=3840 → 封頂 3600")
        XCTAssertEqual(RetryPolicy.nextDelaySeconds(failureCount: 99), 3600)
        XCTAssertEqual(RetryPolicy.nextDelaySeconds(failureCount: 7), 1920, "30*2^6=1920 未超上限")
    }
}
