// swift-tools-version: 6.2
import PackageDescription

// The same language features as the app target's Approachable Concurrency and
// MemberImportVisibility build settings.
let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "LumenKit",
    defaultLocalization: "en",
    platforms: [.macOS("26.2")],
    products: [
        .library(name: "LumenKit", targets: ["LumenKit"])
    ],
    targets: [
        .target(
            name: "LumenKit",
            resources: [
                // Production Product Attestation Authority roots (DER), fetched from the
                // CSA Distributed Compliance Ledger by scripts/update-paa-roots.sh.
                .copy("Resources/PAA"),
                .process("Resources/Localizable.xcstrings"),
                .copy("Resources/PrivacyInfo.xcprivacy"),
            ],
            swiftSettings: swiftSettings,
            linkerSettings: [
                .linkedFramework("Matter")
            ]
        ),
        .testTarget(
            name: "LumenKitTests",
            dependencies: ["LumenKit"],
            // A Matter OTA image made with the Matter SDK's src/app/ota_image_tool.py:
            // vendor 0xFFF1, product 0x8001, version 2 ("2.0"), a 3,000-byte payload.
            resources: [.copy("Resources/test-image.ota")],
            swiftSettings: swiftSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)
