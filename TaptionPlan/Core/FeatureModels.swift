import Foundation
/// 도메인 모델(`TimeSpan` 등)이 `TaptionPlanCore`에 있어 앱·위젯 파일 전체가 보게 한다.
/// 스냅샷과 저장 모델은 `TaptionStoreRepository.swift`가 `TaptionPlanStore`를 다시 내보낸다.
@_exported import TaptionPlanCore
/// 위젯과 함께 쓰는 기록 규칙·표시 엔진(`Shared/`, PKG1128A03)도 저장 패키지에 있다.
@_exported import TaptionPlanStore
/// 진단 로그(PKG1128A04).
@_exported import TaptionDiagnostics
/// 앱·위젯이 함께 쓰는 위젯·Live Activity 공유 코드(PKG1212A06).
@_exported import TaptionWidgetKit

// MARK: - Shared domain vocabulary

// MARK: - Plan and actual records

// `TimeSpan`은 `TaptionPlanCore/Domain/TimeSpan.swift`에 있다.

// MARK: - Categories and templates

// MARK: - Calendar, photo, health, weather

// MARK: - Location and movement

// MARK: - Summaries, review, widget, and settings

// `TaptionDataSnapshot`과 저장 속성 타입은 `TaptionPlanStore/Snapshot/`에 있다.

/// 분류 엔진에도 같은 이름이 있어, 앱에서는 예전처럼 HealthKit 수면 기록(저장소 쪽)을 뜻하게 고정한다.
typealias SleepSession = TaptionPlanStore.SleepSession

// `distanceMeters`·`PlanarDistance`는 `TaptionPlanCore/Domain/GeoPoint.swift`에 있다.
