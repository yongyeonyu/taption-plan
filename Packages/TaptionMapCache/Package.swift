// swift-tools-version: 6.0
import PackageDescription

// 벡터 지도(OpenFreeMap) 자동 오프라인 저장소·캐시·연결 상태(PKG1128A08). MapLibre·UIKit에 끼우는 부분은 앱에 둔다.
let package = Package(
    name: "TaptionMapCache",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "TaptionMapCache", targets: ["TaptionMapCache"])
    ],
    targets: [
        .target(name: "TaptionMapCache"),
        .testTarget(name: "TaptionMapCacheTests", dependencies: ["TaptionMapCache"])
    ]
)
