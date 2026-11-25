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
