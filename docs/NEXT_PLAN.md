# 지금 상태와 다음 순서 (2026-12-04 기준)

남은 항목 자체는 `test.md` `## 남은 작업`(영역별 색인·요청 상세)과 `## 실기기 확인 목록`(기기별 손 순서)에 있고, 이 문서는 지금 상태 요약과 순서만 적는다. 숫자와 상태는 이 날의 것이므로 시작할 때 `git log`·`test.md`로 다시 확인한다. 이전 판(2026-11-27, 빌드 400 기준)은 Git 기록에 있다.

## 0. 지금 상태

- main: `5f786bd2`(LCK1204A01 잠금 화면을 열린 창·안내창 위에, 잠긴 동안 질문·잠금 설정 변경 막음). 그 앞은 PRF1202A01 앱 켜기 두 건(저장해 둔 「오늘」 먼저 보이기, 구매 확인을 기다리는 동안 기록 먼저 읽기).
- 빌드: TestFlight 406(TFB1204A01). 내부 그룹 연결, 외부 그룹 「TP 지인 테스트」 `APPROVED`·`IN_BETA_TESTING`. 406 뒤에 합친 앱 켜기 두 건과 LCK1204A01은 아직 빌드에 없다. App Store 정식 출시는 하지 않음.
- 시험(TFB1204A01, 시뮬레이터 한 대): `TaptionPlanTests` 3,595 통과·0 실패·26 건너뜀, 구조 지표·경계 검사 통과. 빌드 406 실기기 확인은 안 함.
- 꺼 둔 것: Apple PCC(`isPrivateCloudComputeEnabled = false`), 동행 실시간 위치(`TripLiveLocationService.isAvailable`, 외부 시험·출시 전 끄기), 푸시 권한 항목(`aps-environment` 없음).
- 서버: 코드는 고쳤고 배포가 대표 몫으로 남은 것이 여러 건이다 — SEC1128A01(코드 리뷰 서버 항목), CRD1128A02(과금 구멍), RTA1120A02(실시간 소켓, 되돌릴 수 없는 migration), QTA1124A01·VYG1124A01(한도·의미 검색, 시크릿 포함), PKS1130A01(도시 팩 R2 업로드·Algolia 색인).
- 브리지: `pickle-bridge/inbox/`의 3건이 `blocked`(국내선 항공편 카드 조회, 여행 조립 구조, AI 2단 구조).

## 1. 대표가 볼 것

1. 다음 빌드(앱 켜기·잠금 고침 포함)를 올릴지. 올리면 아이폰 11 Pro에서 잠금 화면이 시트·안내창 위에 뜨는지와 켜기 체감을 본다.
2. 위 서버 배포 묶음의 순서와 시점.
3. 기기 확인 목록: `test.md` `## 실기기 확인 목록`. 에이전트의 기기 시험은 아이폰 11 Pro만 쓴다(아이폰 18은 대표의 일상 폰).

## 2. 대표 결정 대기

`test.md` `### 대표 결정 대기`가 정본이다. 그 밖에 문서에 남은 것: 정확도 제안 순서(`docs/ACCURACY_PLAN.md`), 제안서의 「결정」 항목(`docs/PROPOSALS.md`), 판단 못 한 것 신고 파이프라인 7절(`docs/UNRESOLVED_REPORT_PIPELINE.md`), 코드 리뷰 보류 M7·A1과 Watch 명령 길(`docs/CODE_REVIEW_20261124.md`).

## 3. 다음 코드 일 (기기 확인과 무관하게)

`test.md` `## 남은 작업`에서 「코드」로 막힌 줄이 정본이다. 큰 묶음:

1. PRF1202A01 동작 지연: 앱 켜기 약 2.1초, 가계부 다시 열기 약 117ms, 날짜 바꾸기 첫 프레임 약 113ms(`docs/PERFORMANCE_PLAN.md` 「남은 것」).
2. 구조: 배럴 제거(Phase 3)·`AppModel` 조립(Phase 4)·탈출구 65곳(Phase 5) — `docs/ARCHITECTURE_ROADMAP.md`, 남은 리팩토링 — `docs/REFACTOR_TOP20.md`, AI 패키지 이동 P4 — `docs/AI_RELAY_PLAN.md`.
3. 스타일: 남은 같은 값 모서리 5곳·글자 크기·간격(`docs/STYLE_UNIFY.md`), DSR1201A01 나머지 화면.
4. 크레딧 모니터링 1-2~1-5(`docs/CREDITS_MONITORING_PLAN.md`, 구현 지시 대기).

## 4. 그 뒤 후보

여행 공유의 일정 상태 바꾸기(두 기기 확인 뒤), 가계부 「확인 필요」 함 다듬기, 뒤 일정 자동 밀기, 지출을 일정·이동 구간에 직접 잇기, Trip 이식 남은 단위(공금·지갑·환불은 대표 결정 뒤).
