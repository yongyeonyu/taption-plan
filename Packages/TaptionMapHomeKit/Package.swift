// swift-tools-version: 6.0
import PackageDescription

// 지도 홈 화면이 쓰는 계산(PKG1212A03): 하루 재생 배속, 재생·실시간 줌 계획과 부드럽게 하기, 카메라 거리↔배율.
// 화면(SwiftUI·UIKit·MapKit·MapLibre)과 `AppModel`은 모른다. 값만 받고 값만 돌려준다.
let package = Package(
    name: "TaptionMapHomeKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "TaptionMapHomeKit", targets: ["TaptionMapHomeKit"])
    ],
    dependencies: [
        .package(path: "../TaptionPlanCore")
    ],
    targets: [
        .target(
            name: "TaptionMapHomeKit",
            dependencies: [.product(name: "TaptionPlanCore", package: "TaptionPlanCore")]
        ),
        .testTarget(
            name: "TaptionMapHomeKitTests",
            dependencies: ["TaptionMapHomeKit", .product(name: "TaptionPlanCore", package: "TaptionPlanCore")]
        )
    ]
)
