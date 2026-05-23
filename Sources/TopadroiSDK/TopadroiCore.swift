// SPDX-License-Identifier: Apache-2.0
// TopadroiCore — 純邏輯層（無 UIKit / ATT / AdSupport 依賴）。
//
// 把「事件組裝、user_data 建構、offline queue」等與平台無關的邏輯抽出，
// 讓單元測試可在 macOS（swift test）快速執行，不需 iOS 模擬器。
// 平台膠水（UIDevice / ATT / IDFA / URLSession / 持久化）在 Topadroi.swift（#if canImport(UIKit)）。

import Foundation

public struct TopadroiConsent: Equatable {
    public var adTracking: Bool
    public var analytics: Bool
    public init(adTracking: Bool = false, analytics: Bool = false) {
        self.adTracking = adTracking
        self.analytics = analytics
    }
}

public struct TopadroiTraits: Equatable {
    public var email: String?
    public var phone: String?
    public var externalId: String?
    public init(email: String? = nil, phone: String? = nil, externalId: String? = nil) {
        self.email = email; self.phone = phone; self.externalId = externalId
    }
}

public struct TopadroiOptions {
    public var endpoint: String = "https://capi-worker.topadroi.com/v1/mobile/events"
    public var flushInterval: TimeInterval = 30
    public var flushAt: Int = 50
    public var maxQueue: Int = 1000
    public var debug: Bool = false
    public init() {}
}

/// 純邏輯：組 user_data 與 event payload（與後端 /v1/mobile/events schema 一致）。
public enum TopadroiCore {
    /// 組 user_data。idfa 僅在 consent.adTracking 為 true 且非空時帶入（隱私預設安全）。
    public static func buildUserData(
        traits: TopadroiTraits,
        consent: TopadroiConsent,
        appScopedId: String,
        idfv: String?,
        idfa: String?
    ) -> [String: Any] {
        var ud: [String: Any] = ["anon_id": appScopedId]
        if let em = traits.email { ud["em"] = em }
        if let ph = traits.phone { ud["ph"] = ph }
        if let ext = traits.externalId { ud["external_id"] = ext }
        if let idfv = idfv, !idfv.isEmpty { ud["idfv"] = idfv }
        if consent.adTracking, let idfa = idfa, !idfa.isEmpty { ud["idfa"] = idfa }
        return ud
    }

    /// 組單一 event payload。
    public static func buildEvent(
        site: String,
        eventName: String,
        eventId: String,
        eventTime: Int,
        properties: [String: Any],
        userData: [String: Any],
        appMetadata: [String: Any],
        consent: TopadroiConsent
    ) -> [String: Any] {
        [
            "site_id": site,
            "event_name": eventName,
            "event_id": eventId,
            "event_time": eventTime,
            "user_data": userData,
            "event_data": properties,
            "app_metadata": appMetadata,
            "consent": ["ad_tracking": consent.adTracking, "analytics": consent.analytics],
        ]
    }
}

/// 純邏輯的 offline 事件佇列（in-memory；持久化由平台層序列化此陣列）。
/// 執行緒安全由呼叫端（平台層）以 lock 保證；此型別本身不加鎖以利測試。
public final class EventQueue {
    public private(set) var events: [[String: Any]] = []
    private let maxQueue: Int

    public init(maxQueue: Int = 1000) { self.maxQueue = max(1, maxQueue) }

    public var count: Int { events.count }

    /// 加入事件，超過上限丟最舊（回傳是否被丟棄）。
    @discardableResult
    public func enqueue(_ event: [String: Any]) -> Bool {
        events.append(event)
        if events.count > maxQueue {
            events.removeFirst(events.count - maxQueue)
            return true
        }
        return false
    }

    /// 取前 n 筆（送批用），不移除。
    public func head(_ n: Int) -> [[String: Any]] {
        Array(events.prefix(n))
    }

    /// 依 event_id 集合移除（flush 成功後呼叫）。
    public func removeByIds(_ ids: Set<String>) {
        events.removeAll { ids.contains($0["event_id"] as? String ?? "") }
    }

    public func clear() { events.removeAll() }

    public func load(_ arr: [[String: Any]]) { events = arr }
}

/// 純邏輯：指數退避重試延遲（秒）。`failureCount` = 連續失敗次數（0 = 無失敗，用正常間隔）。
/// 避免伺服器不可用 / 離線時密集重試（省電量+網路、降伺服器負載）。確定性，可在 host 單元測試。
public enum RetryPolicy {
    /// `base`：正常 flush 間隔秒數；`cap`：退避上限（預設 3600 秒 = 1 小時）。
    public static func nextDelaySeconds(failureCount: Int, base: Double = 30, cap: Double = 3600) -> Double {
        guard failureCount > 0 else { return base }
        let delay = base * pow(2.0, Double(failureCount - 1))
        return min(delay, cap)
    }
}
