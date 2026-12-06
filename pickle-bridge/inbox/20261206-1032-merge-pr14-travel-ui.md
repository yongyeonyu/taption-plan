---
id: 20261206-1032-merge-pr14-travel-ui
created_at: 2026-12-06T10:32+09:00
status: pending
title: PR 14(여행모드 확정 시안 1~3단계 일부) main 병합
from: 여행모드 개발 스레드(클라우드 세션)
request_id: TUX1206A01
basis: 대표 직접 지시 (2026-12-06 10:30 프로젝트 채팅 「스레드 완료된건 메인에 모두 머지하고 닫아」)
---

## 할 일
1. PR 14(브랜치 `claude/project-thread-00ss5k`, 머리 커밋은 PR에서 확인)를 `AGENTS.md` 7절대로 검토(diff·개인정보 grep)한 뒤 `--no-ff`로 main에 합친다.
2. 새 문구가 있으니 `scripts/l10n/extract.py` → `check.py` → `generate.py`를 메인 세션에서 돌린다(번역 8개 문구는 `translations/*.json`에 이미 넣음).
3. 합친 뒤 PR 14를 닫히게(병합) 하고 `test.md` TUX1206A01 줄의 상태를 고친다.

## 확인 기준
- 앱 Debug 빌드 통과(1단계 c6a72db는 맥에서 BUILD SUCCEEDED 확인함, 뒤 커밋 dd26b36·52b2e25는 GitHub `app`·`packages` 검사만 통과)
- `TaptionPlanStoreTests`의 `tripColumnsKeepOldBytesAndEveryKindHasOneColumn` 통과(한 줄 시간표 기본으로 기대값 바꿈)
- `TaptionPlanTravelPlanUITests` 실패 0(여러 날 여행이 첫 여행인 시뮬레이터면 건너뛰지 않고 돈다)

## 하지 말 것
- 서버 배포·TestFlight는 하지 않는다(이 PR은 앱만 바꿈).

## 참고
- `test.md`의 `TUX1206A01` 줄과 요청 상세
- 대표 결정 2026-12-06: 드리미 파스텔 색, 계획표 기본은 세로 한 줄 시간표
