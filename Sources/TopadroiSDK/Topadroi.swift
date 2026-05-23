// SPDX-License-Identifier: Apache-2.0
// TopadroiSDK — 公開 API + iOS 平台膠水。
//
// 整個檔案以 #if canImport(UIKit) 包覆：iOS/tvOS 才編譯；macOS（swift test）跳過，
// 讓純邏輯（TopadroiCore / EventQueue，見 TopadroiCore.swift）可在 macOS 單元測試快速執行。
//
// 平台職責：app-scoped UUID、ATT/IDFA、IDFV、URLSession 批次上報、UserDefaults 持久化、lifecycle flush。
// 純邏輯（事件組裝、user_data、queue）一律委派 TopadroiCore（與後端 /v1/mobile/events schema 一致）。

#if canImport(UIKit)
import Foundation
import UIKit
#if canImport(AppTrackingTransparency)
import AppTrackingTransparency
#endif
#if canImport(AdSupport)
import AdSupport
#endif

public final class Topadroi {
    public static let shared = Topadroi()
    private init() {}

    private var apiKey = ""
    private var site = ""
    private var options = TopadroiOptions()
    private var consent = TopadroiConsent()
    private var traits = TopadroiTraits()
    private let lock = NSLock()
    private let queue = EventQueue(maxQueue: 1000)
    private var flushTimer: Timer?
    // 指數退避狀態：連續失敗時延後自動 flush，避免伺服器不可用/離線時密集重試。
    private var consecutiveFailures = 0
    private var nextAllowedFlush = Date.distantPast
    private let session = URLSession(configuration: .default)

    private var appScopedId: String {
        let k = "topadroi.app_scoped_id"
        if let v = UserDefaults.standard.string(forKey: k) { return v }
        let v = UUID().uuidString
        UserDefaults.standard.set(v, forKey: k)
        return v
    }

    // MARK: - Public API

    public static func initialize(apiKey: String, site: String, options: TopadroiOptions = TopadroiOptions()) {
        shared.apiKey = apiKey
        shared.site = site
        shared.options = options
        shared.loadQueue()
        shared.startTimer()
        NotificationCenter.default.addObserver(shared, selector: #selector(shared.appWillResignActive),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        shared.log("initialized site=\(site)")
    }

    public static func setConsent(_ consent: TopadroiConsent) { shared.consent = consent }
    public static func identify(_ traits: TopadroiTraits) { shared.traits = traits }

    public static func track(_ event: String, _ properties: [String: Any] = [:]) {
        shared.enqueue(event: event, properties: properties)
    }

    public static func flush() { shared.flushNow(force: true) }

    public static func reset() {
        shared.lock.lock(); shared.queue.clear(); shared.persistQueue(); shared.lock.unlock()
        shared.traits = TopadroiTraits()
    }

    public static func requestTrackingAuthorization(_ completion: ((Bool) -> Void)? = nil) {
        #if canImport(AppTrackingTransparency)
        if #available(iOS 14, *) {
            ATTrackingManager.requestTrackingAuthorization { status in
                let ok = status == .authorized
                shared.consent.adTracking = ok
                completion?(ok)
            }
            return
        }
        #endif
        completion?(false)
    }

    // MARK: - Identity

    private var idfa: String? {
        #if canImport(AppTrackingTransparency) && canImport(AdSupport)
        if #available(iOS 14, *), ATTrackingManager.trackingAuthorizationStatus == .authorized {
            let id = ASIdentifierManager.shared().advertisingIdentifier.uuidString
            return id == "00000000-0000-0000-0000-000000000000" ? nil : id
        }
        #endif
        return nil
    }

    private func appMetadata() -> [String: Any] {
        [
            "platform": "ios",
            "app_version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
            "os_version": UIDevice.current.systemVersion,
            "device_model": UIDevice.current.model,
            "locale": Locale.current.identifier,
            "timezone": TimeZone.current.identifier,
        ]
    }

    // MARK: - Queue（純邏輯委派 TopadroiCore / EventQueue）

    private func enqueue(event: String, properties: [String: Any]) {
        let ud = TopadroiCore.buildUserData(
            traits: traits, consent: consent, appScopedId: appScopedId,
            idfv: UIDevice.current.identifierForVendor?.uuidString, idfa: idfa
        )
        let ev = TopadroiCore.buildEvent(
            site: site, eventName: event, eventId: UUID().uuidString,
            eventTime: Int(Date().timeIntervalSince1970),
            properties: properties, userData: ud, appMetadata: appMetadata(), consent: consent
        )
        lock.lock()
        queue.enqueue(ev)
        if queue.count > options.maxQueue { /* EventQueue 已自行 evict */ }
        let shouldFlush = queue.count >= options.flushAt
        persistQueue()
        lock.unlock()
        if shouldFlush { flushNow() }
    }

    private func flushNow(force: Bool = false) {
        if !force, Date() < nextAllowedFlush { return }   // 退避視窗內，跳過自動 flush
        lock.lock()
        let batch = queue.head(100)
        lock.unlock()
        guard !batch.isEmpty, !apiKey.isEmpty, let url = URL(string: options.endpoint) else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("TopadroiSDK-iOS/0.1", forHTTPHeaderField: "X-SDK-Version")
        if let bundleId = Bundle.main.bundleIdentifier {
            req.setValue(bundleId, forHTTPHeaderField: "X-App-Id")
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["events": batch])

        session.dataTask(with: req) { [weak self] _, resp, err in
            guard let self = self else { return }
            if err == nil, let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                let sentIds = Set(batch.compactMap { $0["event_id"] as? String })
                self.lock.lock()
                self.queue.removeByIds(sentIds)
                self.persistQueue()
                self.lock.unlock()
                self.consecutiveFailures = 0
                self.nextAllowedFlush = .distantPast
                self.log("flushed \(batch.count) events")
            } else {
                self.consecutiveFailures += 1
                let delay = RetryPolicy.nextDelaySeconds(failureCount: self.consecutiveFailures, base: self.options.flushInterval)
                self.nextAllowedFlush = Date().addingTimeInterval(delay)
                self.log("flush failed (retry after \(Int(delay))s backoff): \(err?.localizedDescription ?? "http error")")
            }
        }.resume()
    }

    private func startTimer() {
        flushTimer?.invalidate()
        flushTimer = Timer.scheduledTimer(withTimeInterval: options.flushInterval, repeats: true) { [weak self] _ in
            self?.flushNow()
        }
    }

    @objc private func appWillResignActive() { flushNow() }

    private func persistQueue() {
        if let data = try? JSONSerialization.data(withJSONObject: queue.events) {
            UserDefaults.standard.set(data, forKey: "topadroi.queue")
        }
    }
    private func loadQueue() {
        if let data = UserDefaults.standard.data(forKey: "topadroi.queue"),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            queue.load(arr)
        }
    }

    private func log(_ msg: String) { if options.debug { print("[Topadroi] \(msg)") } }
}
#endif
