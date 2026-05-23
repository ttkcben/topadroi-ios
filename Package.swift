// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TopadroiSDK",
    platforms: [.iOS(.v14)],
    products: [
        .library(name: "TopadroiSDK", targets: ["TopadroiSDK"]),
    ],
    targets: [
        .target(name: "TopadroiSDK", resources: [.copy("PrivacyInfo.xcprivacy")]),
        .testTarget(name: "TopadroiSDKTests", dependencies: ["TopadroiSDK"]),
    ]
)
