// swift-tools-version: 6.0
import PackageDescription

// 하루 기록을 만드는 엔진 묶음(PKG1128A05): 센서·HealthKit 기록 → 장소·이동·수면·층 판정 → 경로 타임라인·요약·백업.
// 화면(SwiftUI·UIKit·MapKit)과 `AppModel`은 모른다. 앱은 결과 값만 받아 그린다.
let package = Package(
    name: "TaptionDayEngine",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "TaptionDayEngine", targets: ["TaptionDayEngine"])
    ],
    dependencies: [
        .package(path: "../TaptionPlanCore"),
        .package(path: "../TaptionActivityEngine"),
        .package(path: "../TaptionRouteEngine"),
        .package(path: "../TaptionClassifierEngine"),
        .package(path: "../TaptionPlanStore"),
        .package(path: "../TaptionWatchSync"),
        .package(path: "../TaptionTransit"),
        .package(path: "../TaptionDiagnostics"),
        .package(path: "../TaptionAssistant")
    ],
    targets: [
        .target(
            name: "TaptionDayEngine",
            dependencies: [
                .product(name: "TaptionPlanCore", package: "TaptionPlanCore"),
                .product(name: "TaptionActivityEngine", package: "TaptionActivityEngine"),
                .product(name: "TaptionRouteEngine", package: "TaptionRouteEngine"),
                .product(name: "TaptionClassifierEngine", package: "TaptionClassifierEngine"),
                .product(name: "TaptionPlanStore", package: "TaptionPlanStore"),
                .product(name: "TaptionWatchSync", package: "TaptionWatchSync"),
                .product(name: "TaptionTransit", package: "TaptionTransit"),
                .product(name: "TaptionDiagnostics", package: "TaptionDiagnostics"),
                .product(name: "TaptionRules", package: "TaptionAssistant")
            ]
        ),
        .testTarget(
            name: "TaptionDayEngineTests",
            dependencies: [
                "TaptionDayEngine",
                .product(name: "TaptionPlanCore", package: "TaptionPlanCore"),
                .product(name: "TaptionPlanStore", package: "TaptionPlanStore"),
                .product(name: "TaptionWatchSync", package: "TaptionWatchSync"),
                .product(name: "TaptionTransit", package: "TaptionTransit")
            ]
        )
    ]
)
