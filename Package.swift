// swift-tools-version:5.9
import PackageDescription

// The modules have plain names. The name of the program stands in Sources/BrowserCore/Product.swift only.
let wholeProgram: [SwiftSetting] = [.unsafeFlags(["-cross-module-optimization"], .when(configuration: .release))]

let package = Package(
    name: "Browser",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "browser", targets: ["Browser"]), .executable(name: "AdminHelper", targets: ["AdminHelper"])],
    targets: [
        .target(name: "BrowserCore", swiftSettings: wholeProgram),
        .executableTarget(name: "Browser", dependencies: ["BrowserCore", "FileWorker", "Archives"], swiftSettings: wholeProgram),
        // The only part that changes files.
        .target(name: "FileWorker", dependencies: ["Archives"], swiftSettings: wholeProgram),
        // Moves and deletes single items with the rights of the administrator. No part of the program itself: scripts/bundle.sh puts it into it as data.
        .executableTarget(name: "AdminHelper"),
        // Reads and makes archives as streams of bytes. It opens no file and changes none.
        .target(name: "Archives", swiftSettings: wholeProgram),
        // Makes folders and a Trash for tests, only below one place.
        .target(name: "TestFolders", dependencies: ["FileWorker"], path: "Tests/TestFolders"),
        .testTarget(name: "BrowserCoreTests", dependencies: ["BrowserCore", "TestFolders"]),
        // A program that ends itself in the middle of a change.
        .executableTarget(name: "Victim", dependencies: ["FileWorker", "TestFolders"], path: "Tests/Victim"),
        .testTarget(name: "FileWorkerTests", dependencies: ["FileWorker", "Archives", "TestFolders", "Victim", "AdminHelper"]),
        .testTarget(name: "ArchivesTests", dependencies: ["Archives", "FileWorker", "TestFolders"]),
        .testTarget(name: "BrowserTests", dependencies: ["Browser", "BrowserCore", "FileWorker", "TestFolders", "AdminHelper"]),
    ]
)
