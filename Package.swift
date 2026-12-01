// swift-tools-version: 6.4

import PackageDescription

let GUILinkerSettings: [LinkerSetting] = [
    .unsafeFlags(["-Xlinker", "/SUBSYSTEM:WINDOWS"], .when(configuration: .release)),
    // Update the entry point to point to the generated swift function, this lets us keep the same main method
    // for debug/release
    .unsafeFlags(["-Xlinker", "/ENTRY:mainCRTStartup"], .when(configuration: .release)),
    .unsafeFlags(["-Xlinker", "Samples/Assets/SampleApp.res"]),
    // 嵌入 supportedOS 声明（输入法需要，原因见清单文件）
    .unsafeFlags(["-Xlinker", "/MANIFEST:EMBED", "-Xlinker", "/MANIFESTINPUT:Samples/Assets/Compat.manifest"]),
]

let package = Package(
    name: "RsUI",
    products: [
        .library(
            name: "RsUI",
            targets: ["RsUI"]
        ),
        .executable(
            name: "SampleApp",
            targets: ["SampleApp"]
        ),
        .executable(
            name: "PageControlTests",
            targets: ["PageControlTests"]
        ),
        .executable(
            name: "WindowTests",
            targets: ["WindowTests"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/rayman-zhao/swift-cwinrt", branch: "main"),
        .package(url: "https://github.com/rayman-zhao/swift-windowsfoundation", branch: "main"),
        .package(url: "https://github.com/rayman-zhao/swift-uwp", branch: "main"),
        .package(url: "https://github.com/rayman-zhao/swift-windowsappsdk", branch: "main"),
        .package(url: "https://github.com/rayman-zhao/swift-winui", branch: "main"),
        .package(url: "https://github.com/rayman-zhao/swift-cppwinrt", branch: "main"),
        .package(url: "https://github.com/rayman-zhao/RsFoundation", branch: "main"),
    ],
    targets: [
        .target(
            name: "RsUI",
            dependencies: [
                .product(name: "CWinRT", package: "swift-cwinrt"),
                .product(name: "WindowsFoundation", package: "swift-windowsfoundation"),
                .product(name: "UWP", package: "swift-uwp"),
                .product(name: "WinAppSDK", package: "swift-windowsappsdk"),
                .product(name: "WinUI", package: "swift-winui"),
                .product(name: "CppWinRT", package: "swift-cppwinrt"),
                .product(name: "RsFoundation", package: "RsFoundation"),
            ],
        ),
        .executableTarget(
            name: "SampleApp",
            dependencies: [
                "RsUI"
            ],
            path: "Samples",
            resources: [
                .process("Assets")
            ],
            // 下游应用示例：叶子应用采用 defaultIsolation（框架侧为显式 @MainActor）
            swiftSettings: [.defaultIsolation(MainActor.self)],
            linkerSettings: GUILinkerSettings,
        ),
        .executableTarget(
            name: "PageControlTests",
            dependencies: [
                "RsUI"
            ],
            path: "Tests/PageControlTests",
        ),
        .executableTarget(
            name: "WindowTests",
            dependencies: [
                "RsUI"
            ],
            path: "Tests/WindowTests",
        ),
        .testTarget(
            name: "RsUITests",
            dependencies: [
                "RsUI"
            ]
        ),
    ]
)
