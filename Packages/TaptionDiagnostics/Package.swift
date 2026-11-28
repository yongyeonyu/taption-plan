// swift-tools-version: 6.0
import PackageDescription

// 진단 로그 기록·묶기·iCloud 내보내기(PKG1128A04). 앱과 위젯이 함께 쓴다.
let package = Package(
    name: "TaptionDiagnostics",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "TaptionDiagnostics", targets: ["TaptionDiagnostics"])
    ],
    dependencies: [
        .package(path: "../TaptionPlanCore"),
        .package(path: "../TaptionPlanStore"),
        .package(path: "../TaptionWatchSync")
    ],
    targets: [
        .target(
            name: "TaptionDiagnostics",
            dependencies: [
                .product(name: "TaptionPlanCore", package: "TaptionPlanCore"),
                .product(name: "TaptionPlanStore", package: "TaptionPlanStore"),
                .product(name: "TaptionWatchSync", package: "TaptionWatchSync")
            ]
        ),
        .testTarget(name: "TaptionDiagnosticsTests", dependencies: ["TaptionDiagnostics"])
    ]
)
