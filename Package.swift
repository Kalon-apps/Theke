// swift-tools-version:5.9
import PackageDescription

// The modules have plain names. The name of the program stands in Sources/BrowserCore/Product.swift only.
let wholeProgram: [SwiftSetting] = [.unsafeFlags(["-cross-module-optimization"], .when(configuration: .release))]

let package = Package(
    name: "Browser",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "browser", targets: ["Browser"])],
    targets: [
        .target(name: "BrowserCore", swiftSettings: wholeProgram),
        .executableTarget(name: "Browser", dependencies: ["BrowserCore", "FileWorker"], swiftSettings: wholeProgram),
        // The only part that changes files.
        .target(name: "FileWorker", swiftSettings: wholeProgram),
        // Makes folders and a Trash for tests, only below one place.
        .target(name: "TestFolders", dependencies: ["FileWorker"], path: "Tests/TestFolders"),
        .testTarget(name: "BrowserCoreTests", dependencies: ["BrowserCore", "TestFolders"]),
        // A program that ends itself in the middle of a change.
        .executableTarget(name: "Victim", dependencies: ["FileWorker"], path: "Tests/Victim"),
        .testTarget(name: "FileWorkerTests", dependencies: ["FileWorker", "TestFolders", "Victim"]),
        .testTarget(name: "BrowserTests", dependencies: ["Browser", "BrowserCore", "FileWorker", "TestFolders"]),
    ]
)
