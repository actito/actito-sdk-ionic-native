// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CapacitorActitoInAppMessaging",
    platforms: [.iOS(.v16)],
    products: [
        .library(
            name: "CapacitorActitoInAppMessaging",
            targets: ["ActitoInAppMessagingPlugin"])
    ],
    dependencies: [
        .package(url: "https://github.com/ionic-team/capacitor.git", from: "9.0.0"),
        .package(url: "https://github.com/Actito/actito-sdk-ios.git", from: "5.3.0"),
    ],
    targets: [
        .target(
            name: "ActitoInAppMessagingPlugin",
            dependencies: [
                .product(name: "Capacitor", package: "capacitor"),
                .product(name: "ActitoKit", package: "actito-sdk-ios"),
                .product(name: "ActitoInAppMessagingKit", package: "actito-sdk-ios"),
            ],
            path: "ios/Sources/ActitoInAppMessagingPlugin"),
    ]
)
