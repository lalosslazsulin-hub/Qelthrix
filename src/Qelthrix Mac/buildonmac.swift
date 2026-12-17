#!/usr/bin/env swift
import Foundation

struct BuildConfig {
    let appName = "Qelthrix"
    let bundleID = "com.qelthrix.macos"
    let minMacOS = "14.0"
    let buildDir = URL(fileURLWithPath: ".build/macos", isDirectory: true)
    var appBundle: URL { buildDir.appendingPathComponent("\(appName).app", isDirectory: true) }
    var contentsDir: URL { appBundle.appendingPathComponent("Contents", isDirectory: true) }
    var macOSDir: URL { contentsDir.appendingPathComponent("MacOS", isDirectory: true) }
    var resourcesDir: URL { contentsDir.appendingPathComponent("Resources", isDirectory: true) }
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
func run(_ executable: String, _ args: [String], cwd: URL? = nil) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = args
    process.currentDirectoryURL = cwd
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
    try fm.createDirectory(at: config.macOSDir, withIntermediateDirectories: true)
    try fm.createDirectory(at: config.resourcesDir, withIntermediateDirectories: true)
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

func compileCCore(config: BuildConfig) throws -> [String] {
    let cFiles = collectFiles(in: "Sources", withExtension: "c")
    var objectFiles: [String] = []
    for cFile in cFiles {
        let base = URL(fileURLWithPath: cFile).deletingPathExtension().lastPathComponent
        let objPath = config.buildDir.appendingPathComponent("\(base).o").path
        try run("/usr/bin/xcrun", [
            "-sdk", "macosx", "clang", "-c", cFile,
            "-O3", "-std=c17", "-arch", "arm64", "-arch", "x86_64",
            "-mmacosx-version-min=\(config.minMacOS)",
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
    for metalFile in metalFiles {
        let base = URL(fileURLWithPath: metalFile).deletingPathExtension().lastPathComponent
        let airPath = config.buildDir.appendingPathComponent("\(base).air").path
        try run("/usr/bin/xcrun", [
            "-sdk", "macosx", "metal", "-c", metalFile,
            "-mmacosx-version-min=\(config.minMacOS)",
            "-o", airPath
        ])
        airFiles.append(airPath)
    }
    let metallibPath = config.resourcesDir.appendingPathComponent("default.metallib").path
    try run("/usr/bin/xcrun", ["-sdk", "macosx", "metallib"] + airFiles + ["-o", metallibPath])
}

func compileSwiftExecutable(config: BuildConfig, cObjects: [String]) throws {
    let swiftFiles = collectFiles(in: "Sources", withExtension: "swift")
    let armBinary = config.buildDir.appendingPathComponent("\(config.appName)-arm64").path
    let x86Binary = config.buildDir.appendingPathComponent("\(config.appName)-x86_64").path
    let finalBinary = config.macOSDir.appendingPathComponent(config.appName).path
    let bridgingHeader = "Sources/Core/include/qelthrix_core.h"

    for (arch, outPath) in [("arm64", armBinary), ("x86_64", x86Binary)] {
        var args = [
            "-sdk", "macosx", "swiftc",
            "-O", "-parse-as-library",
            "-target", "\(arch)-apple-macos\(config.minMacOS)",
            "-import-objc-header", bridgingHeader,
            "-framework", "SwiftUI", "-framework", "Metal",
            "-framework", "MetalKit", "-framework", "Charts"
        ]
        args.append(contentsOf: swiftFiles)
        args.append(contentsOf: cObjects)
        args.append(contentsOf: ["-o", outPath])
        try run("/usr/bin/xcrun", args)
    }
    try run("/usr/bin/lipo", ["-create", armBinary, x86Binary, "-output", finalBinary])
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
        "LSMinimumSystemVersion": config.minMacOS,
        "NSHighResolutionCapable": true
    ]
    let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    try data.write(to: config.contentsDir.appendingPathComponent("Info.plist"))
}

func signBundle(config: BuildConfig) throws {
    try run("/usr/bin/codesign", ["--force", "--deep", "--sign", "-", config.appBundle.path])
}

do {
    let config = BuildConfig()
    print("Preparing \(config.appName).app bundle...")
    try prepareDirectories(config: config)
    let cObjects = try compileCCore(config: config)
    try compileMetalShaders(config: config)
    try compileSwiftExecutable(config: config, cObjects: cObjects)
    try writeInfoPlist(config: config)
    try signBundle(config: config)
    print("Built universal macOS app at \(config.appBundle.path)")
} catch {
    fputs("Error: \(error)\n", stderr)
    exit(1)
}
