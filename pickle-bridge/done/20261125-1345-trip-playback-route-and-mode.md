---
id: 20261125-1345-trip-playback-route-and-mode
created_at: 2026-11-25T13:45+09:00
status: done
request_id: TRP1125A01
finished_at: 2026-11-25T14:32+09:00
commit: "17ae6fab"
title: 여행 계획 실제 경로 및 이동 수단 표시 개선
from: 비야
---

# 여행 계획(Trip Playback) 실제 경로 및 이동 수단(버스·지하철·택시·도보) 표시 개선 (TRP1125A01)

## 배경
- 현재 `MapHomeTripPlayback.swift`의 `MapHomeTripPlaybackPath`는 기록이 없는 여행 계획 날짜에서 일정 핀 사이를 **직선 보간**으로만 이동합니다.
- 또한 `TripImportModel`에서 `travelFromPrevious` (`mode`: `walk | transit | car | taxi | flight`, `minutes`)를 파싱하고 있으나, 타임라인 및 지도 재생 화면에서 **버스·지하철·택시·자동차·도보 등 이동 수단**이 직관적으로 보이지 않습니다.
- 여행 계획 보기 및 하루 재생 시 실제 이동 경로와 교통수단이 함께 보이도록 개선해 주세요.

## 요구사항
1. **일정 간 이동 수단(Mode) 표시**
   - `TripImportItem`의 `travelMode` (`walk`, `transit`, `car`, `taxi`, `flight`) 및 `type == .transfer` 일정을 바탕으로, 일정 사이 이동 구간에 **교통수단 아이콘과 라벨**(도보·대중교통/지하철/버스·택시·자동차·항공)이 타임라인/일정 목록과 지도 재생 HUD에 표시되게 해 주세요.
   - `travelFromPrevious`가 있는 경우 앞 일정 종료~다음 일정 시작 사이의 이동 구간으로 연결해 주세요.
2. **직선 대신 실제 예상 경로(Route) 기반 재생**
   - `MapHomeTripPlaybackPath` 및 지도 오버레이가 일정 핀 사이를 단순 직선으로 잇지 않고, `MKDirections` / `MapHomeExpectedRouteOverlays`를 활용해 **실제 도로·도보·대중교통 경로 좌표열**을 생성해 선을 그리고, 화랑이가 그 경로를 따라 이동하도록 개선해 주세요.
   - 네트워크 오류나 경로 미지원 구간(예: `flight` 또는 해외 일부 구간)에 한해서만 기존 직선(또는 대권항로) 폴백을 사용해 주세요.
   - 이동 수단별로 선 스타일/색상(또는 기존 `MapHomeRoute` / `ExpectedRoute` 스타일)을 구분해 주면 더욱 좋습니다.
3. **성능 및 기존 기록 보호**
   - 실제 GPS 기록(`actuals`)이 있는 날의 기존 재생 로직에는 영향이 없어야 합니다.
   - 예상 경로 계산 결과는 날짜·스탑 키 기준으로 캐시해 재생 프레임마다 재요청하지 않도록 해 주세요.
4. **검증**
   - `test.md` 기준 관련 단위 테스트(이동 수단 매핑, 경로 폴백, 캐시 키 등)를 추가·실행해 통과 여부를 보고해 주세요.

## 클로드 코드 회신

- 처리: 완료
- 요청 ID: TRP1125A01 (`test.md` 「검증 기록」·「실기기 확인 목록」)
- 시작·끝: 2026-11-25 13:48 ~ 14:32 (KST)
- 커밋: `17ae6fab` 작업, 이 커밋 문서 이동
- 바꾼 파일: `TaptionPlan/UI/` `MapHomeTripLegs.swift`(새)·`MapHomeTripPlayback.swift`·`TravelRoutes.swift`·`TravelModeSupport.swift`·`TripImportSheet.swift`·`MapHomePlaceBookTools.swift`·`MapHomeView+Lifecycle.swift`·`MapHomeView+Playback.swift`, `TaptionPlan/Core/TripShareMapping.swift`, `AppFeatureSettings.swift`, `TripItemStatusTests.swift`, `UIText.xcstrings`, `scripts/l10n/`, `test.md`
- 요구 1(이동 수단 표시): 가져오기 미리보기, 일정 목록의 구간 줄(아이콘·라벨·분), 홈 지도 재생·시각 훑기의 아래 배지. 화랑이 장면도 수단을 따라감.
- 요구 2(실제 길): 홈 지도의 계획 선을 구간별 `MKDirections` 길로 그리고 수단별 색, 화랑이가 그 길로 이동.
- 요구 3(기록 보호·캐시): 기록이 있는 날의 재생은 그대로. 길은 좌표+수단 키로 메모리 캐시, 재생 장면마다 요청하지 않음.
- 요구 4(검증): 새 시험 6건(수단 매핑, transfer 처리, 항공 시각, 길·직선 폴백, 길찾기 종류·캐시 키, 가져오기 저장). 전체 `TaptionPlanTests` 3,496건(건너뜀 26) 실패 0. 구조 지표·엔진 임포트 경계·번역 점검(실패 0) 통과. 시뮬레이터에서 미리보기·목록·택시 도로 길·택시와 지하철 배지 확인.
- 지시서와 다른 점
  - Apple 길찾기가 대중교통 선을 주지 않아 **버스·대중교통은 도로 길로 대신**함. 지하철·기차·항공은 곧은 선(대권 항로 안 함).
  - 날짜 키 대신 **좌표(소수 4자리)+수단 키** 캐시. 메모리에만 두며 실패한 구간은 앱을 다시 켜기 전에는 다시 묻지 않음.
  - `MapHomeExpectedRouteOverlays`는 쓰지 않고 기존 여행 길 저장소(`TravelRouteStore`)를 넓힘. 길 따라 움직이는 계산은 `MapHomeExpectedRoutePlaybackMath`를 씀.
- 알림
  - 저장 항목 `travelMode`·`travelMinutes`를 더함(없으면 키 생략). 전에 가져온 여행은 다시 가져와야 수단이 보임(transfer 제목·항공편 종류는 동작). 공유 방에는 수단을 싣지 않음.
  - 항공 구간은 비행 시간 동안 이동하고, 장소 사이 transfer 일정 핀은 재생 길에서 빠짐. 계획 선은 기록이 있는 날에도 길을 따라감.
  - 여행 화면의 지도는 바꾸지 않음.
  - 함께 고침: 여행 화면에서 연 AI 가져오기 화면의 제목·일정 글자가 흰색으로 안 보이던 것.
- 확인 안 함: 실기기, 재생 단추 연속 재생, 도보·버스·항공 구간 화면, 네트워크 끊김 화면, 카카오·구글·오프라인 지도의 선.
- 참고: 지시서에 frontmatter와 `basis`가 없어 대기 문서로 보고 처리했고, 이 회신과 함께 frontmatter를 넣음.
