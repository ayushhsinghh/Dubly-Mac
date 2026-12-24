// swift-tools-version: 6.0
import PackageDescription
import Foundation
let ort = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Vendor/onnxruntime-osx-arm64-1.22.0").path
let package = Package(name: "Dubly-Mac", platforms: [.macOS("14.2")], targets: [
    .target(name: "AudioBridge", cSettings: [.unsafeFlags(["-I", ort + "/include"])],
        linkerSettings: [.unsafeFlags(["-L", ort + "/lib", "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
                         .linkedLibrary("onnxruntime")]),
    .executableTarget(name: "Dubly", dependencies: ["AudioBridge"]),
    .testTarget(name: "DublyTests", dependencies: ["Dubly"], linkerSettings: [.unsafeFlags(["-Xlinker","-rpath","-Xlinker",ort + "/lib"])])
], swiftLanguageModes: [.v5])
