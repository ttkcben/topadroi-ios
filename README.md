# TopadroiSDK for iOS

A lightweight event-collection SDK for iOS. It buffers events on-device (offline queue with
exponential-backoff retry), batches them, and forwards them over HTTPS to your **topadroi**
server endpoint for downstream processing. The SDK is a thin client — all routing, transformation, and delivery
logic lives server-side.

- **Minimum iOS**: 14.0 · **Swift**: 5.9 · **Distribution**: Swift Package Manager (tag-based)
- Server endpoint (default): `https://capi-worker.topadroi.com/v1/mobile/events`

## Installation (Swift Package Manager)

In `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/ttkcben/topadroi-ios.git", from: "0.1.0")
]
```

Or in Xcode: **File ▸ Add Package Dependencies…** and paste
`https://github.com/ttkcben/topadroi-ios.git`.

## Quick start

```swift
import TopadroiSDK

// 1) Initialize once (e.g. in AppDelegate / App init)
Topadroi.initialize(apiKey: "YOUR_SITE_API_KEY", site: "YOUR_SITE_ID")

// 2) Ask for tracking permission BEFORE enabling ad tracking (App Store requirement).
Topadroi.requestTrackingAuthorization { authorized in
    // The SDK only attaches IDFA when authorized == true.
}

// 3) Set the consent state you collected from the user.
Topadroi.setConsent(TopadroiConsent(adTracking: false, analytics: true))

// 4) (Optional) Identify the user — only pass PII you are lawfully allowed to.
Topadroi.identify(TopadroiTraits(email: "user@example.com"))

// 5) Track events.
Topadroi.track("purchase", ["value": 49.99, "currency": "USD"])

// 6) Flush is automatic (timer + on background); you can also force it.
Topadroi.flush()
```

The API key is supplied by **you** at runtime — nothing secret is embedded in this SDK.

## Privacy & Compliance — your responsibilities

> **Read this before shipping.** This SDK is a tool. When you embed it, **you are the data
> controller** and you are solely responsible for lawful, compliant use. topadroi processes
> the data you send strictly as a **processor on your behalf**, under your topadroi service
> agreement / Data Processing Addendum.

You must:

1. **Obtain valid user consent** before collecting or transmitting personal data, as required
   by the laws applicable to your users (e.g. GDPR / UK GDPR, ePrivacy, CCPA/CPRA, LGPD).
2. **Present the App Tracking Transparency (ATT) prompt** and only enable ad tracking after the
   user authorizes it. The SDK attaches IDFA **only** when `adTracking` consent is set and ATT
   is authorized — but invoking the prompt and honoring the user's choice is your responsibility.
3. **Maintain a privacy policy** that discloses what you collect, that data is processed by a
   third-party processor (topadroi) and onward services, and how users exercise their rights.
4. **Only send data you are permitted to send.** Do not pass email, phone, or other identifiers
   without a lawful basis and consent.
5. **Complete your App Store privacy label.** This SDK ships an Apple Privacy Manifest
   (`PrivacyInfo.xcprivacy`) describing the data it can transmit and its required-reason API use;
   your **app-level** privacy declarations remain your responsibility.
6. **Do not transmit Restricted Data.** Do not send children's data (COPPA / under-16 without
   verifiable parental consent) or special-category/sensitive data (health, biometrics, precise
   geolocation without consent, government IDs, etc.). See the Acceptable Use Policy below.

## Apple Privacy Manifest

The package includes `Sources/TopadroiSDK/PrivacyInfo.xcprivacy`, declaring: Device ID
(IDFA/IDFV, used for advertising/analytics, only with consent), Product Interaction (events),
and `UserDefaults` access (reason `CA92.1`, used to persist the offline queue). It also lists
`capi-worker.topadroi.com` as a tracking domain. Review and reconcile this with your own app's
data collection before submission.

## Terms of Service & data processing

**By integrating this SDK and transmitting data to the topadroi Service, you agree to the topadroi
Terms of Service.** Use of the Service is governed by:

- **Terms of Service** — https://www.topadroi.com/legal/terms
- **Acceptable Use Policy** (Restricted Data & prohibited uses) — https://www.topadroi.com/legal/acceptable-use
- **Data Processing Addendum** (you = controller, topadroi = processor) — https://www.topadroi.com/legal/dpa
- **Privacy Policy** — https://www.topadroi.com/legal/privacy

Among other things, you represent that you have obtained all required end-user consents, that you
will not transmit Restricted Data, and that you will indemnify topadroi for claims arising from your
data or your breach of these terms. The Apache-2.0 license below covers the SDK **source code**; it
does not replace the Terms that govern use of the **Service**.

## Disclaimer of warranty & limitation of liability

This software is provided **"AS IS", without warranty of any kind**, and the authors and
copyright holders shall not be liable for any claim, damages, or other liability arising from
its use, to the maximum extent permitted by law. See **Sections 7 and 8 of the Apache License,
Version 2.0** in [LICENSE](./LICENSE).

## Trademarks

Apple, App Store, IDFA, and related marks are trademarks of Apple Inc. All other product and
platform names are trademarks of their respective owners. References are descriptive only and
do not imply any endorsement of, or affiliation with, this SDK or topadroi.

## License

Licensed under the **Apache License, Version 2.0**. See [LICENSE](./LICENSE) and [NOTICE](./NOTICE).
