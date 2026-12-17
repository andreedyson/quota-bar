// swift-tools-version: 6.0
import Foundation
import PackageDescription

// With the Command Line Tools selected instead of Xcode, SwiftPM does not find the
// Swift Testing macro plugin by itself. Point the test target at it when it exists.
let testingPlugin = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
let developerFolder = try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link")
let usesCommandLineTools = developerFolder?.contains("CommandLineTools")
    ?? !FileManager.default.fileExists(atPath: "/Applications/Xcode.app")
let testFlags: [SwiftSetting] = usesCommandLineTools && FileManager.default.fileExists(atPath: testingPlugin)
    ? [.unsafeFlags(["-load-plugin-library", testingPlugin])]
    : []

let package = Package(
    name: "QuotaBar",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "QuotaBarCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(
            name: "QuotaBar",
            dependencies: ["QuotaBarCore"],
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"),
            ]
        ),
        .testTarget(
            name: "QuotaBarCoreTests",
            dependencies: ["QuotaBarCore"],
            swiftSettings: [.swiftLanguageMode(.v5)] + testFlags
        ),
    ]
)
