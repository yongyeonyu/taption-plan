// swift-tools-version: 6.0
import PackageDescription

// 가계부 규칙 묶음(PKG1128A07): 결제 문자 읽기·AI가 보탠 읽기 규칙·받은 글함, 통행료(영업소 요금·같은 길·할인·카카오 예상),
// 메모 금액, 돈 표기. 장부(`LedgerBook`)·검토함·중계 호출·화면은 앱에 있다. 화면·기기 프레임워크를 모른다.
let package = Package(
    name: "TaptionLedgerRules",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "TaptionLedgerRules", targets: ["TaptionLedgerRules"])
    ],
    dependencies: [
        .package(path: "../TaptionLedgerCore"),
        .package(path: "../TaptionPlanCore"),
        .package(path: "../TaptionPlanStore"),
        .package(path: "../TaptionDayEngine"),
        .package(path: "../TaptionWatchSync"),
        .package(path: "../TaptionAssistant")
    ],
    targets: [
        .target(
            name: "TaptionLedgerRules",
            dependencies: [
                .product(name: "TaptionLedgerCore", package: "TaptionLedgerCore"),
                .product(name: "TaptionPlanCore", package: "TaptionPlanCore"),
                .product(name: "TaptionPlanStore", package: "TaptionPlanStore"),
                .product(name: "TaptionDayEngine", package: "TaptionDayEngine"),
                .product(name: "TaptionRules", package: "TaptionAssistant"),
                .product(name: "TaptionAssistantProtocol", package: "TaptionAssistant"),
                .product(name: "TaptionWatchSync", package: "TaptionWatchSync")
            ]
        ),
        .testTarget(name: "TaptionLedgerRulesTests", dependencies: ["TaptionLedgerRules"])
    ]
)
