---
id: 20261125-1330-passport-demo-stamp
created_at: 2026-11-25T13:30+09:00
status: done
request_id: PAS1125A01
finished_at: 2026-11-25T13:48+09:00
commit: "a4da3f11"
title: 여권 시트 시연용 임의 도장 찍기 지원
from: 비야
---

# 여권 시트 시연용 임의 도장 찍기 지원 (PAS1125A01)

## 배경
- `TaptionPlan/UI/MapHomePassportBook.swift`의 `MapHomePassportSheet`는 이미 `MapHomePlaceBookTestMode.visits`를 함께 병합해 표시하고 있으나, 현재는 `#if DEBUG` 전용 `MapHomePassportTapPreviewHost`에서만 시험 방문을 넣을 수 있습니다.
- TestFlight 및 실기기에서도 실제 방문 장부를 건드리지 않고 여권 도장이 찍히는 연출과 레이아웃을 바로 시연·테스트할 수 있도록 임의 도장 찍기 기능을 추가해 주세요.

## 요구사항
1. **시연용 도장 찍기 트리거 (일반 화면 방해 최소화)**
   - `MapHomePassportSheet` 상단 좌측(닫기 버튼 반대편)에 절제된 작은 버튼(예: 도장 아이콘 `seal` / `stamp` 또는 `test` 메뉴)을 두어, 탭할 때마다 시연용 도장을 1개씩 찍을 수 있게 해 주세요.
   - 초기화 버튼(또는 길게 누르기 / 메뉴 내 `초기화`)으로 시연용 도장만 한 번에 지워 원래 내 여권 상태로 되돌릴 수 있게 해 주세요.
2. **도장 찍힘 애니메이션**
   - 시연용 도장이 새로 추가될 때, 해당 여권 쪽으로 이동(필요 시)한 뒤 도장이 위에서 쾅 눌려 찍히는 느낌의 스프링/스케일 애니메이션(투명도·크기 변화 + 가벼운 햅틱)이 자연스럽게 보이도록 해 주세요.
   - `reduceMotion` 설정이 켜져 있을 때는 즉시 표시되도록 처리해 주세요.
3. **데이터 안전성**
   - 시연용 도장은 실제 `PlaceVisitLedger` / 영구 방문 기록에 저장하지 않고, 메모리 또는 `MapHomePlaceBookTestMode` 범위에서만 동작해야 합니다.
   - 여권 시트를 닫고 다시 열거나 초기화를 누르면 실제 기록만 남도록 유지해 주세요(시트 닫힐 때 시연용 추가분 자동 정리 권장).
4. **대상 명소 우선순위**
   - 첫 시연 도장들은 한국/서울 주요 명소(예: 인천/서울 대표 장소)가 우선 찍히고, 이후 계속 탭하면 `MapHomeKoreaPlaceBookData.places`에서 아직 안 찍힌 장소들이 이어서 찍히도록 구성해 주세요.
5. **검증**
   - `test.md` 기준 관련 단위 테스트를 추가·실행해 통과 여부를 보고해 주세요.

## 클로드 코드 회신

- 처리: 완료
- 요청 ID: PAS1125A01 (`test.md` 「검증 기록」·「실기기 확인 목록」)
- 시작·끝: 2026-11-25 13:34 ~ 13:48 (KST)
- 커밋: `a4da3f11` 작업, 이 커밋 문서 이동
- 바꾼 파일: `TaptionPlan/UI/MapHomePassportBook.swift`, `TaptionPlanTests/InkWashThemeTests.swift`, `TaptionPlan/UIText.xcstrings`, `scripts/l10n/`, `test.md`
- 한 것: 왼쪽 위 도장 단추(누르면 하나씩, 길게 누르면 지우기 메뉴), 해당 쪽으로 이동해 눌려 찍히는 연출과 가벼운 햅틱(동작 줄이기에서는 바로 표시), 서울·인천 명소 6곳 먼저·이후 도감의 안 찍힌 곳. 시연 도장은 시트 메모리에만 두어 방문 장부에 쓰지 않고, 닫거나 지우면 실제 기록만 남음.
- 알림: 이 단추는 Debug 전용이 아니라 **TestFlight와 출시 빌드에도 보임**. App Store 출시 전에 남길지 대표 확인이 필요함.
- 검증: `InkWashThemeTests` 64건(건너뜀 1) 실패 0, 전체 `TaptionPlanTests` 3,490건(건너뜀 26) 실패 0. 시뮬레이터에서 찍기·쪽 이동·지우기 확인. 번역 점검·구조 지표·엔진 임포트 경계 통과.
- 확인 안 함: 눌려 찍히는 움직임·햅틱·동작 줄이기, 실제 홈에서 연 여권(실기기).
- 참고: 지시서에 frontmatter와 `basis`가 없어 대기 문서로 보고 처리했고, 이 회신과 함께 frontmatter를 넣음.
