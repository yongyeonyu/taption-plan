# 리팩토링 상위 20개 — 규칙과 남은 일 (RFT1116A01)

지금 상태(2026-12-04): 2026-11-16에 고른 상위 20개 파일은 모두 끝났다(RFT1116A01~A03, RFT1124A08, RFT1125A01·A04·A05, RFT1128A06, REF1130A02~A05). 마지막 남았던 `AppShellView`는 RFT1128A06(`c2890e49`)에서 686줄로, `MapHomeTimeSidebar` `sidebarBody`는 REF1130A03(`1343b282`)에서 나눴고, `SettingsView`는 LGC1117A01(`163f7933`)에서 파일째 걷혔다. 동결 파일 목록(`docs/architecture-baseline.json` `frozen_files`)은 비어 있어 어느 파일도 1,200줄을 넘으면 실패한다. 표·전후 줄 수·결과 1~10의 상세는 Git 기록(`git log --grep=RFT1 --grep=REF1130`)과 `test.md` `## 검증 기록`에 있다.

## 지킬 것

- 동작·저장 형식·화면·문구·접근성 식별자·번역 키는 바꾸지 않고 구조만 고친다.
- 방법: 줄 범위를 그대로 새 파일로 옮기고, 클래스·actor는 `extension`으로 감싼다. 저장 속성은 원래 타입에 남긴다. 다른 파일에서 쓰게 된 `private` 이름만 internal로 푼다.
- 긴 함수는 결과를 고정하는 시험을 먼저 만들고(원본에서 통과) 쪼갠다. 뷰는 그림을 뽑아 바이트 비교로 확인한 예가 있다(REF1130A03).
- 새 Swift 파일은 손으로 `project.pbxproj`에 등록한다(폴더 동기화 방식 아님). 다른 브랜치도 고치므로 새 줄은 원본 파일 줄 바로 뒤에 넣는다.
- 새 파일로 옮긴 영어 표가 있으면 번역 추출기 경로(`scripts/l10n/extract.py` `EN_TABLES`)도 고친다.
- 고르는 법(다시 뽑을 때): `TaptionPlan/`·`Packages/*/Sources`·위젯·Watch·`server/trip-relay/src`의 300줄 이상 파일에 점수 = 줄 수 ÷ 1,200 × 40(최대 100) + 가장 긴 함수 ÷ 100 × 12(최대 36) + 최상위 타입·extension 수 × 0.8(최대 20) + 3개월 수정 횟수 × 0.4(최대 24) + 파일 안 6줄 중복 × 0.2(최대 12).

## 대표 결정

- 홈 시트 표시 불리언 29개를 enum 하나로 묶지 않는다. 한 번 묶었다가(RFT1125A03, `bb3acc82`) 대표가 「묶지 마」로 되돌렸다(`2eca040d`). 「동시에 두 시트가 뜨는 장면」이 실제로 있는지 확인되기 전에는 다시 제안하지 않는다.

## 남은 일

1. 하루 갱신의 다시 계산(`recomputing`) 분기 시험: `ClassificationBackfillTests`가 준비 단계만 다룬다(REF1130A02의 남은 것).
2. 긴 함수 `vectorMapAnnotationOverlay`(`UI/MapHomeView+Routes.swift`, 약 325줄).
3. 옛 「지도 여행 모드」 잔여: `planBand`(`MapHomeView+Timeline`·`MapHomeTimeSidebar`, 늘 빈 값)와 `TravelPlanBand`·`TravelTripSchedule`(+ `MapHomeRailPlanSpan`, `TripImportSheet.travelPlanBand`는 `[]`만 돌려줌). 단위 시험(`TripItemStatusTests` 등)이 있는 순수 계산이라 시험과 함께 걷는다. `MapHomeTripPlanSheet`는 CLN1124A02에서 지웠고, 「여행 계획 추가」 문구는 카탈로그에서 이미 빠졌다(2026-12-04 확인).
4. 중계 부르기를 `RelayCall`로 모으지 않고 둔 곳(RFT1124A01): `AssistantRealtime`(WebSocket), `AssistantKeys.registerScopedKey`·`AssistantCommands`(`Retry-After` 원문 헤더를 `AssistantServerRefusal.parse`에 넘김), `AssistantKeys.revokeScopedKey`, `StoreKitSupport`·`ServerRecordSearch`(`TripRelay.commandRequest`), 손으로 만든 `URLRequest`(`AnnouncementFeed`·`TripPublicSearch`·`TripPackSearch`·`MapHomeKakaoSearch`·`BusStopCheck`), `TravelPlacePhotos`. 넓은 구조 일은 `docs/ARCHITECTURE_V2.md` 6절.
