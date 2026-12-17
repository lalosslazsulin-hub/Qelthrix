#!/usr/bin/env swift
import Foundation

enum TargetPlatform: String {
    case simulator = "iphonesimulator"
    case device = "iphoneos"
}

struct BuildConfig {
    let appName = "Qelthrix"
    let bundleID = "com.qelthrix.ios"
    let minIOS = "17.0"
    let platform: TargetPlatform
    let buildDir: URL
    var appBundle: URL { buildDir.appendingPathComponent("\(appName).app", isDirectory: true) }

    init(platform: TargetPlatform) {
        self.platform = platform
        self.buildDir = URL(fileURLWithPath: ".build/\(platform.rawValue)", isDirectory: true)
    }
}

enum BuildError: Error, CustomStringConvertible {
    case commandFailed(String, Int32)
    var description: String {
        switch self {
        case .commandFailed(let cmd, let code):
            return "Build failed (\(code)): \(cmd)"
        }
    }
}

@discardableResult
func run(_ executable: String, _ args: [String]) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = args
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    process.waitUntilExit()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    let output = String(data: data, encoding: .utf8) ?? ""
    if process.terminationStatus != 0 {
        print(output)
        throw BuildError.commandFailed(([executable] + args).joined(separator: " "), process.terminationStatus)
    }
    return output
}

func prepareDirectories(config: BuildConfig) throws {
    let fm = FileManager.default
    if fm.fileExists(atPath: config.appBundle.path) {
        try fm.removeItem(at: config.appBundle)
    }
    try fm.createDirectory(at: config.appBundle, withIntermediateDirectories: true)
}

func collectFiles(in directory: String, withExtension ext: String) -> [String] {
    let root = URL(fileURLWithPath: directory)
    guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
        return []
    }
    return enumerator.compactMap { item -> String? in
        guard let url = item as? URL, url.pathExtension == ext else { return nil }
        return url.path
    }.sorted()
}

func targetTriple(for config: BuildConfig) -> String {
    switch config.platform {
    case .simulator:
        return "arm64-apple-ios\(config.minIOS)-simulator"
    case .device:
        return "arm64-apple-ios\(config.minIOS)"
    }
}

func compileCCore(config: BuildConfig) throws -> [String] {
    let cFiles = collectFiles(in: "Sources", withExtension: "c")
    var objectFiles: [String] = []
    for cFile in cFiles {
        let base = URL(fileURLWithPath: cFile).deletingPathExtension().lastPathComponent
        let objPath = config.buildDir.appendingPathComponent("\(base).o").path
        try run("/usr/bin/xcrun", [
            "-sdk", config.platform.rawValue, "clang", "-c", cFile,
            "-O3", "-std=c17",
            "-target", targetTriple(for: config),
            "-I", "Sources/Core/include",
            "-o", objPath
        ])
        objectFiles.append(objPath)
    }
    return objectFiles
}

func compileMetalShaders(config: BuildConfig) throws {
    let metalFiles = collectFiles(in: "Sources", withExtension: "metal")
    guard !metalFiles.isEmpty else { return }
    var airFiles: [String] = []
    let minFlag = config.platform == .simulator
        ? "-mios-simulator-version-min=\(config.minIOS)"
        : "-miphoneos-version-min=\(config.minIOS)"

    for metalFile in metalFiles {
        let base = URL(fileURLWithPath: metalFile).deletingPathExtension().lastPathComponent
        let airPath = config.buildDir.appendingPathComponent("\(base).air").path
        try run("/usr/bin/xcrun", [
            "-sdk", config.platform.rawValue, "metal", "-c", metalFile,
            minFlag, "-o", airPath
        ])
        airFiles.append(airPath)
    }
    let metallibPath = config.appBundle.appendingPathComponent("default.metallib").path
    try run("/usr/bin/xcrun", ["-sdk", config.platform.rawValue, "metallib"] + airFiles + ["-o", metallibPath])
}

func compileSwiftExecutable(config: BuildConfig, cObjects: [String]) throws {
    let swiftFiles = collectFiles(in: "Sources", withExtension: "swift")
    let binaryPath = config.appBundle.appendingPathComponent(config.appName).path
    let bridgingHeader = "Sources/Core/include/qelthrix_core.h"

    var args = [
        "-sdk", config.platform.rawValue, "swiftc",
        "-O", "-parse-as-library",
        "-target", targetTriple(for: config),
        "-import-objc-header", bridgingHeader,
        "-framework", "SwiftUI", "-framework", "UIKit",
        "-framework", "Metal", "-framework", "MetalKit", "-framework", "Charts"
    ]
    args.append(contentsOf: swiftFiles)
    args.append(contentsOf: cObjects)
    args.append(contentsOf: ["-o", binaryPath])
    try run("/usr/bin/xcrun", args)
}

func writeInfoPlist(config: BuildConfig) throws {
    let plist: [String: Any] = [
        "CFBundleName": config.appName,
        "CFBundleDisplayName": config.appName,
        "CFBundleIdentifier": config.bundleID,
        "CFBundleExecutable": config.appName,
        "CFBundleVersion": "1",
        "CFBundleShortVersionString": "1.0.0",
        "CFBundlePackageType": "APPL",
        "LSRequiresIPhoneOS": true,
        "MinimumOSVersion": config.minIOS,
        "UIDeviceFamily":,
        "UIApplicationSceneManifest": [
            "UIApplicationSupportsMultipleScenes": true
        ],
        "UILaunchScreen": [:] as [String: Any],
        "UISupportedInterfaceOrientations": [
            "UIInterfaceOrientationPortrait",
            "UIInterfaceOrientationLandscapeLeft",
            "UIInterfaceOrientationLandscapeRight"
        ],
        "UISupportedInterfaceOrientations~ipad": [
            "UIInterfaceOrientationPortrait",
            "UIInterfaceOrientationPortraitUpsideDown",
            "UIInterfaceOrientationLandscapeLeft",
            "UIInterfaceOrientationLandscapeRight"
        ]
    ]
    let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    try data.write(to: config.appBundle.appendingPathComponent("Info.plist"))
}

func signBundle(config: BuildConfig) throws {
    let identity = config.platform == .simulator ? "-" : (ProcessInfo.processInfo.environment["CODESIGN_IDENTITY"] ?? "-")
    try run("/usr/bin/codesign", ["--force", "--deep", "--sign", identity, config.appBundle.path])
}

do {
    let arg = CommandLine.arguments.dropFirst().first ?? "simulator"
    let platform: TargetPlatform = (arg == "device") ? .device : .simulator
    let config = BuildConfig(platform: platform)

    print("Building \(config.appName).app for \(platform.rawValue)...")
    try prepareDirectories(config: config)
    let cObjects = try compileCCore(config: config)
    try compileMetalShaders(config: config)
    try compileSwiftExecutable(config: config, cObjects: cObjects)
    try writeInfoPlist(config: config)
    try signBundle(config: config)
    print("Built universal iOS/iPadOS app at \(config.appBundle.path)")
} catch {
    fputs("Error: \(error)\n", stderr)
    exit(1)
}
