// swift-tools-version: 6.0
import PackageDescription

// 앱과 위젯 확장이 함께 쓰는 위젯·Live Activity 공유 코드(PKG1212A06): 앱 그룹 저장소, 위젯 페이로드,
// Live Activity 속성, 고양이 애니메이션. 예전에는 같은 파일을 두 타깃에 따로 컴파일했다.
// SwiftUI·ActivityKit·UIKit을 쓰는 iOS 전용 패키지라 맥 `swift test` 대신 시뮬레이터 `xcodebuild test`로 시험한다.
// 엔진·앱 모델(`AppModel`)은 모른다.
let package = Package(
    name: "TaptionWidgetKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "TaptionWidgetKit", targets: ["TaptionWidgetKit"])
    ],
    dependencies: [
        .package(path: "../TaptionPlanCore"),
        .package(path: "../TaptionPlanStore"),
        .package(path: "../TaptionDiagnostics"),
        .package(path: "../TaptionWatchSync")
    ],
    targets: [
        .target(
            name: "TaptionWidgetKit",
            dependencies: [
                .product(name: "TaptionPlanCore", package: "TaptionPlanCore"),
                .product(name: "TaptionPlanStore", package: "TaptionPlanStore"),
                .product(name: "TaptionDiagnostics", package: "TaptionDiagnostics"),
                .product(name: "TaptionWatchSync", package: "TaptionWatchSync")
            ]
        ),
        // iOS 시뮬레이터에서 `xcodebuild test -scheme TaptionWidgetKit`으로 돈다(TDB1212A02).
        .testTarget(
            name: "TaptionWidgetKitTests",
            dependencies: [
                "TaptionWidgetKit",
                .product(name: "TaptionPlanCore", package: "TaptionPlanCore"),
                .product(name: "TaptionPlanStore", package: "TaptionPlanStore")
            ]
        )
    ]
)
