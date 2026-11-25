---
id: 20261125-0840-app-tests-codec-write-speed-flaky
created_at: 2026-11-25T08:40+09:00
status: done
request_id: CIF1125A01
finished_at: 2026-11-25T10:30+09:00
commit: "18212407"
title: app-tests 실패 — 코덱 쓰기 속도 비교 시험이 공유 러너 잡음에 흔들림(코드 회귀 아님)
from: 비야
basis: 대표 직접 지시 (2026-11-25 새벽 「CI 실패 지시 올려」)
---

## 할 일

1. `TaptionPlanTests/TaptionStoreColumnCodingTests.swift`의 `testColumnCodecIsFasterThanTheLegacyJSONPath()` **쓰기 비교 한 줄(252행)** 을 공유 러너 잡음에 견디게 고칩니다.
   - 지금: `XCTAssertLessThan(freshWrite, legacyWrite * 0.95, "쓰기가 5% 이상 빠르지 않다: \(write)")`
   - 바꿀 것: 읽기 쪽(254행)과 같은 방식으로 **큰 퇴행만 잡는 상한**으로 바꿉니다. 권장(추천):
     ```swift
     XCTAssertLessThan(freshWrite, legacyWrite * 1.05, "쓰기가 예전 경로보다 5% 넘게 느려졌다: \(write)")
     ```
     `print("codec 1,000행 쓰기 …")` 줄은 **지우지 않습니다.** 실제 배수(로컬 1.20~1.25×)는 CI 로그에서 그 줄로 읽습니다.
   - 엄격한 「5% 이상 빠름」 단언을 꼭 남기고 싶으면 CI가 아니라 **로컬 전용**으로 옮깁니다: `ProcessInfo.processInfo.environment["CODEC_BENCH"] == "1"`일 때만 `legacyWrite * 0.95` 단언을 돌리고, 환경 변수가 없으면 상한 단언만 돌립니다. (둘 중 하나만 하세요. 상한을 1.05×로 두고 엄격 단언을 조건부로 더하는 조합이 가장 낫습니다.)
2. 시험을 고친 커밋으로 CI를 다시 돌려 `app-tests`가 초록인지 확인하고, 그 실행 로그의 `codec 1,000행 쓰기 …` 값(쓰기·읽기 배수)을 회신에 그대로 적습니다.
3. `test.md`에 새 요청 ID(AGENTS.md 2절)를 만듭니다. 비어 있으면 `CIF1125A01`로 잡아 주세요(이미 쓰였으면 2절대로 새로). `## 남은 작업` 「성능·구조」에 한 줄, `### 요청 상세`에 원인·해결·검증 기준, 그리고 `## 검증 기록` 맨 위에 결과 절(실제 값)을 남깁니다.
4. 확인이 끝나면 `pickle-bridge/README.md` 3·4절대로 `## 클로드 코드 회신`을 적고 `status: done`·`finished_at`·`commit`을 넣어 `done/`으로 `git mv`합니다.

## 확인 기준

- `TaptionStoreColumnCodingTests` 전체가 시뮬레이터에서 통과합니다. 동등성(행 단위 비교)·충돌 판정·비유한값·읽기 60% 상한 단언은 **손대지 않고 그대로** 통과해야 합니다.
- 제품 코드(`TaptionStoreColumnCoding`, `TaptionReadingRowCodec`, `SensorReading` 행 경로)는 **한 줄도 바뀌지 않았습니다** — `git diff --stat`으로 보여 주세요.
- CI `app-tests`가 통과하고, 로그에 벤치 `print` 줄이 남아 있습니다.
- `test.md`에 요청 ID·검증 기록이 실제 실행 값으로 남아 있습니다. 돌리지 않은 것은 「확인 안 함」으로 적습니다.

## 하지 말 것

- **코덱 제품 코드를 「느려졌다」고 고치지 마세요.** 이번 실행에서는 예전 경로 기준값 자체가 130.4ms → 217.6ms로 같이 느려졌습니다(아래 참고). 회귀가 아니라 측정 환경 문제입니다.
- 단언을 지워서 시험을 「항상 통과」로 만들지 마세요. 없애는 게 아니라 상한(1.05×)이나 로컬 전용 플래그로 옮기는 것입니다. 벤치 `print` 줄도 남깁니다.
- 다른 시험의 단언 완화·`XCTSkip` 추가, 다른 실패 항목(`TripSharePlanTests` 잠금 시험, `DayStoreV3Tests` 간헐 `database is locked`, `TravelModeView`)을 이 지시에 묶어 건드리지 마세요.
- 파일 삭제·서버 배포·TestFlight 업로드·계정·결제 없음. `AGENTS.md` 4절 「대표 결정」 변경 없음.
- CI 재실행은 대표가 원할 때만 하세요(아래 참고 마지막 줄).

## 참고

- 실패 실행: https://github.com/yongyeonyu/taption-plan/actions/runs/45450532671 — 커밋 `e872310`(2026-11-25 02:36 KST 푸시), 잡 `app-tests`(33분 18초), 스텝 `Test app (unit tests)`, `##[error]Process completed with exit code 65`.
- 실패 줄(로그 그대로):
  - `TaptionPlanTests/TaptionStoreColumnCodingTests.swift:252: error: -[TaptionPlanTests.TaptionStoreColumnCodingTests testColumnCodecIsFasterThanTheLegacyJSONPath] : XCTAssertLessThan failed: ("0.21771204471588135") is not less than ("0.2067256510257721") - 쓰기가 5% 이상 빠르지 않다: 217.6ms → 217.7ms (1.00×)`
  - `Failing tests:` 목록에 이 시험 **하나뿐**입니다. 나머지 단위 시험은 통과했고, `** TEST FAILED **` 뒤 `exit code 65`가 이 한 건 때문입니다.
- **회귀가 아니라는 근거(확인함)**
  - `e872310`은 `docs/REFACTOR_TOP20.md` **1줄 추가·1줄 삭제**만 한 문서 커밋입니다. 코드 변경 0(`gh api repos/.../commits/e872310` 파일 목록).
  - 47초 앞서 푸시된 `bb3acc8`(같은 코드)의 실행 45450388549는 **성공**했고, 그 로그의 같은 시험 줄은 `codec 1,000행 쓰기 130.4ms → 104.3ms (1.25×), 읽기 89.0ms → 83.5ms (1.07×)`입니다.
  - 실패 실행에서는 **예전 경로 기준값이 130.4 → 217.6ms(1.67×)로 같이 올라갔습니다.** 새 경로만 느려진 게 아니라 측정 구간 전체가 느려져 비율이 1.00으로 눌린 것입니다. 러너 간섭으로 읽는 것이 맞습니다.
  - 이 시험은 원래 잡음에 약했습니다: `test.md` 2,038행(0.90× 실패 → 단독 3회 통과), 2,071행(42.4 → 47.1ms 실패, 단독 재실행 11건 실패 0). 2026-11-21 `bb7e698d`에서 **읽기** 허용을 10% → 60%로 이미 넓혔고, **쓰기 5%만** 그대로 남아 있었습니다.
  - 시험 주석도 같은 말을 합니다: 「읽기는 같은 함수를 서로 다른 행에 돌려 비교하는 것이라 공유 CI 러너에서는 잡음이 30%까지 났다」. 쓰기도 같은 러너에서 같은 방식(`bestOf(3)` + `Date()` 벽시계)으로 잽니다.
- **영향 범위**: 이 한 시험이 `app-tests` 잡 전체를 빨갛게 만들어, 다른 회귀가 생겨도 묻힙니다. 앱·패키지·relay·architecture 잡은 이번 실행에서 모두 성공했습니다.
- 같은 날 다른 실행의 실패는 **별건**입니다(이번 지시 범위 밖): 45394322246 `app-tests`는 `TripSharePlanTests.testMovingAndDeletingAPlaceWithManyDetailsStaysWithinTheLockLimit`(「다 쓰고 잠금을 푼다」)와 `checkout` 중 github.com 443 연결 실패, 45427698915는 러너 미배정(`The job was not acquired by Runner of type hosted`), 45377841229 `packages`는 `DayStoreV3Tests.testConcurrentColdOpensInitializeOneV3Schema`(`database(code: 10, message: "disk I/O error")`, 기존 간헐 계열).
- 선택(대표 확인 필요): 문서 커밋 `e872310`만 재실행(`gh run rerun 45450532671`)해 같은 시험이 통과하는지 보는 방법이 있습니다. 같은 코드가 이미 1.25×로 통과한 전례가 있어 재실행은 **대표가 원할 때만** 하세요.

## 클로드 코드 회신

- 처리: 완료
- 요청 ID: CIF1125A01 (`test.md` 「요청 상세」·「검증 기록」)
- 시작·끝: 2026-11-25 09:33 ~ 10:05 (KST, CI 대기 포함)
- 커밋: `18212407` 작업, 이 커밋 문서 이동
- 바꾼 파일: `TaptionPlanTests/TaptionStoreColumnCodingTests.swift`(5줄 추가·1줄 삭제), `test.md`. 코덱 제품 코드는 바꾸지 않음.
- 한 것: 쓰기 단언을 `legacyWrite * 1.05` 상한으로 바꾸고, `* 0.95` 단언은 `CODEC_BENCH=1`일 때만. `print` 줄·다른 단언은 그대로.
- 검증: 시뮬레이터 `TaptionStoreColumnCodingTests` 11건 실패 0(환경 변수 없이 쓰기 1.23×, `CODEC_BENCH=1`로 1.28×). CI 실행 45519257746 `app-tests` 3,483건(건너뜀 27) 실패 0, 로그 `codec 1,000행 쓰기 153.1ms → 128.5ms (1.19×), 읽기 90.0ms → 88.2ms (1.02×)`.
- 확인 안 함: 이 변경만 둔 상태의 로컬 전체 시험(이어진 커밋에서 3,486건 실패 0). 실패했던 옛 실행의 재실행(지시대로 하지 않음).
- 참고: 같은 날 로컬 전체 시험에서 부하가 높을 때 다른 속도 시험 `testThirtyDayAppColdAndWarmLoadP95StaysInteractive`도 한 번 실패했음(재실행 통과). 이 지시 범위 밖이라 고치지 않음.

