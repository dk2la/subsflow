// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Subsflow",
    platforms: [.iOS(.v27), .macOS(.v27)],
    products: [
        .library(name: "SubsflowCore", targets: ["SubsflowCore"]),
        .library(name: "SubsflowAdapters", targets: ["SubsflowAdapters"]),
        .library(name: "SubsflowStorage", targets: ["SubsflowStorage"]),
    ],
    targets: [
        // All behaviour. Knows nothing about IMAP, models or the Keychain.
        .target(name: "SubsflowCore"),
        // Mailboxes and receipt readers that plug into the core, for both iOS and macOS.
        .target(name: "SubsflowAdapters", dependencies: ["SubsflowCore"]),
        // Keeps the core's data on disk, for both iOS and macOS.
        .target(name: "SubsflowStorage", dependencies: ["SubsflowCore"]),
        // The detection tool. Mac only.
        .executableTarget(name: "subsflow-scan", dependencies: ["SubsflowCore", "SubsflowAdapters"]),
        .testTarget(name: "SubsflowCoreTests", dependencies: ["SubsflowCore"]),
        .testTarget(name: "SubsflowAdaptersTests", dependencies: ["SubsflowCore", "SubsflowAdapters"]),
        .testTarget(name: "SubsflowStorageTests", dependencies: ["SubsflowCore", "SubsflowStorage"]),
    ]
)
