// swift-tools-version: 6.0
import PackageDescription

// 이동 수단 판정·지하철 역/선로 자료·센서 근거 색인(PKG1128A01).
// 기록 모델(`TaptionPlanStore`)만 알고 UIKit·MapKit·HealthKit·앱 상태는 모른다.
let package = Package(
    name: "TaptionTransit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "TaptionTransit", targets: ["TaptionTransit"])
    ],
    dependencies: [
        .package(path: "../TaptionPlanCore"),
        .package(path: "../TaptionPlanStore"),
        .package(path: "../TaptionWatchSync")
    ],
    targets: [
        .target(
            name: "TaptionTransit",
            dependencies: [
                .product(name: "TaptionPlanCore", package: "TaptionPlanCore"),
                .product(name: "TaptionPlanStore", package: "TaptionPlanStore"),
                .product(name: "TaptionWatchSync", package: "TaptionWatchSync")
            ]
        ),
        .testTarget(
            name: "TaptionTransitTests",
            dependencies: [
                "TaptionTransit",
                .product(name: "TaptionPlanCore", package: "TaptionPlanCore"),
                .product(name: "TaptionPlanStore", package: "TaptionPlanStore"),
                .product(name: "TaptionWatchSync", package: "TaptionWatchSync")
            ]
        )
    ]
)
