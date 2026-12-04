# 전체 코드 리뷰 (2026-11-24, RVW1124A01) — 남은 것

지금 상태(2026-12-04): 결함 표 48건 가운데 46건은 코드로 고쳐 지웠다(RVW1124A02·A06, REV1124 묶음, REL1128A01~A10, CLN1124A01·A02, QTA1124A01, SEC1128A02~05). 참조 없는 코드 삭제(6절)도 CLN1124A02에서 끝났다. 고친 내용은 Git 기록(`git log --grep=<ID>`)과 `test.md` `## 검증 기록`에 있다. 아래는 아직 열린 것뿐이다.

대표 지시(2026-11-24) 「모든 기능 및 모든 코드에 대한 상세 코드 리뷰」의 결과다. 등급: P0(지금 깨짐·자료 손실) · P1(실제로 일어날 버그·개인정보·보안) · P2(드문 경우·방어·성능).

## 1. 보류

| # | 등급 | 위치 | 무엇이 틀렸나 → 실패 시나리오 | 보류 이유 |
| --- | --- | --- | --- | --- |
| M7 | P1 | `UI/MapHomeGoogleMap.swift:13` | 구글이 키를 거절해도 안내·폴백이 없다. 잘못된 키로 시뮬레이터에서 확인하니 타일 완료 콜백이 그대로 와 「콜백 없음」 판정은 못 쓴다(재현함) | 판정 방법 필요 |
| A1 | P1 | `UI/AppShellView.swift:17`, `TaptionPlanApp.swift:36`, `UX/AppModel.swift:740` | `@State` 기본값의 `AppModel(...)`이 뷰 초기화마다 만들어져, 버려지는 인스턴스가 전역 참조·WCSession delegate를 가져갈 수 있다(실행으로 확인 안 됨) | 진단 로그로 재현 안 됨(REL1128A10) |

## 2. 서버 항목은 배포를 확인할 것 (대표 몫)

서버 항목 S1·S3~S7·S9~S11은 코드로 고쳤다(S2는 앱). 배포가 남은 줄은 `test.md` SEC1128A01(S1·S6·S9·S11, SEC1128A02~05)·CLN1124A01(S7, `[triggers]`)·QTA1124A01(S10)에 있고, S3·S4·S5는 배포 여부를 그 줄들과 서버 배포 기록으로 확인한다.

## 3. 그 밖에 남은 확인

- M1(구글 지도 재생 발자국 층): 겹침 순서는 기기 확인.
- A7(위치 토글 인텐트): 위젯 프로세스 메모리는 실측하지 않음.
- Watch `sendCommand` 둘을 지웠으므로 Watch에서 계획 명령을 보내는 길은 지금 없다. Watch 역할 결정(iPhone이 설정, Watch는 백그라운드·페이스)과 맞는지 대표 확인.
- 삭제 뒤 새로 참조가 없어진 것(목록 밖이라 남김): `ActivityFragmentCorrectionEngine`·`MapHomeLocationButtonState`·`TripUnpinnedItemStatusList`(시험만 씀), `TimelineDetailSection`. `TravelSegmentGroup`은 `Packages/TaptionPlanStore`에 있어 남김.
