---
id: 20261210-1013-sleep-accuracy-without-watch
created_at: 2026-12-10T10:13+09:00
status: done
finished_at: 2026-12-14T13:30+09:00
commit: f9580ca9, 78b3e19d, 92c0e0cd
title: Screen Time API 유지(경로 A) + 워치 없는 기기 수면 판정 정확도 보강
from: 비야
request_id: SLP1210A01
basis: 대표 직접 지시 (2026-12-10 10:11 음성 통화 — "어, 이거 유지해야지. 그래야 앱 워치 없는 사람들도 수면 시간 측정이 정확하게 되지." / 10:11 "어, 그렇게 하라고 브릿지에 추가해 놔?")
---

## 할 일

대표님이 심사 대응 방향을 **경로 A(Screen Time API 유지)**로 확정하셨습니다. 근거는 수면 판정입니다 — 워치를 차지 않는 사용자도 수면 시간이 정확히 측정돼야 한다는 것이 이 기능을 지키는 이유입니다. 동시에, 국내에서는 Screen Time 데이터가 오지 않는 경우가 실제로 있으므로 그 빈자리를 다른 근거로 메우는 작업을 함께 넣습니다.

1. **Screen Time API는 삭제하지 않는다.** `ScreenTimeUsageService.swift`와 Family Controls 엔타이틀먼트를 유지합니다. (제거안 = 경로 B는 채택하지 않습니다.)
2. **심사 통과용 설정을 갖춘다** — Xcode 타깃 `SystemCapabilities`에 `Family Controls`와 `Family Controls App and Website Usage` 등록, `com.taption.plan` App Store 배포 프로파일 재발급(현행 INVALID), 아카이브 후 `codesign -d --entitlements :-`로 메인 앱에 두 기 키가 실렸는지 확인. 심사 노트에 Screen Time 사용 목적(본인 기기 사용 기록 + 수면의 보조 근거, 외부 전송 없음) 를 명시.
3. **국내처럼 데이터 접근이 안 되는 지역을 “정상 상태”로 처리한다** — `authorizationStatus`가 `.notDetermined`이거나 데이터 접근 불가인 경우를 죽은 경로·오류가 아니라 “앱 사용 근거 없음” fallback으로 취급하고, 수면 판정 엔진이 그 사실을 알고 돌게 합니다.
4. **워치 없는 사용자의 수면 판정을 보강한다.** 기기에 이미 있는 신호를 묶어 근거를 두텁게 합니다.
   - HealthKit `sleepAnalysis` (설치된 서드파티 수면 앱 기록 포함)
   - CoreMotion 동작 이력 (`CMMotionActivityManager.queryActivityStarting`) — 정지/이동/걷기
   - 충전 상태(`powerState.isCharging`) + 집 위치(`isAtHome`)
   - 화면 켜짐/꺼짐·밝기 표본 (UIScreen)
   - 걸음·이동 기록
   - (선택) 앱 사용 기록 — 오는 경우에만 “깨어 있을 근거”로 가중
5. **근거를 숨기지 않는다.** 수면 구간에 대해 어떤 근거로 그렇게 판정했는지(워치 수면 / HealthKit / 동작·충전·위치 추정) 를 내부 기록에 남기고, 추정인 경우 UI에서도 “추정”임이 드러나게 합니다. 근거가 부족한 밤은 구간을 억지로 만들지 않는 쪽을 우선합니다.

## 확인 기준

- `xcodebuild build -scheme TaptionPlan -configuration Release` 성공, FamilyControls·DeviceActivity·ManagedSettings 링크가 그대로 유지됨(Screen Time 유지 확인).
- 국내 기기(권한 미승인 상태)에서 어제 실행해도 오류·빈 상태 경고가 사용자에게 노출되지 않고, 수면 기록이 HealthKit·동작·충전·위치 근거로 정상 생성된다.
- 워치 없이 하로밤 지난 뒤 수면 구간과 기상 시각이 생성되고, 그 근거 분류가 기록에 남는다.
- 권한 승인 화면 목록에 앱 사용시간 항목이 실제로 추가되어 `.appUsage` 승인을 요청할 수 있다(`requestAppUsageAuthorization` 호출부 연결).

## 하지 말 것

- `ScreenTimeUsageService.swift`·Family Controls 엔타이틀먼트·App ID capability 삭제 금지.
- 앱 사용 기록·수면 기록을 서버로 올리지 말 것 (모든 처리는 기기 안).
- 키·토큰·실제 좌표·집·동네 이름을 저장소에 쓰지 말 것(`AGENTS.md` 8절).

## 참고

- `work/bokki-plan-screen-time-audit-2026-12-10.md` (비야 측 분석, 기준 커밋 `fefed6f`) — 5장(경로 A)의 설정·심사 문구, 6-3장(대체 수면 근거 표).
- `TaptionPlan/Core/PhoneSleepScoreAdapter.swift:100-103` — 현재 `source == .appUsage`를 wake 근거로 쓰는 지점.
- `Packages/TaptionDayEngine/…/SleepFusion.arbitrate` — 워치 수면이 있으면 휴대폰 추정을 버리는 규칙.

## 클로드 코드 회신

- 처리: 일부 — 2~5번은 완료, 1번(스크린 타임 유지)은 2026-12-13 대표 결정으로 바뀜
- 요청 ID: SLP1210A01 (`test.md` 검증 기록, `## 실기기 확인 목록` 아이폰 11 줄)
- 시작·끝: 2026-12-10 구현(다른 세션, PR #21·#22) / 2026-12-14 확인·회신 (KST)
- 커밋: `f9580ca9`(#21)·`78b3e19d`(#22) 작업, `92c0e0cd` 기록, 이 문서 이동 커밋
- 바꾼 파일(#21·#22): `TaptionPlan/Core/ScreenTimeUsageService.swift`, `TaptionPlan/Core/PhoneSleepScoreAdapter.swift`, `Packages/TaptionClassifierEngine/…/PhoneSleepScore.swift`, `Packages/TaptionPlanStore/…/SleepProvenance.swift`, `TaptionPlan/UI/PermissionOnboardingSheet.swift`, `TaptionPlan/UX/AppModel+Permissions.swift`, `docs/APP_STORE_REVIEW_NOTES.md` 외
- 1번이 바뀐 까닭: 2026-12-13 App Review가 Family Controls 권한 없이 스크린 타임 API를 쓴다며 1.0 심사를 멈췄다. 대표가 「출시 빌드에서 빼기」를 골랐다(STA1213A01). Release(빌드 418부터)에는 스크린 타임 코드·엔타이틀먼트·권한 줄이 없고 Debug에만 남는다. `ScreenTimeUsageService.swift`·Debug 엔타이틀먼트·capability는 지우지 않았다. 다시 넣으려면 Family Controls 배포 엔타이틀먼트 신청부터 한다(심사 노트 초안은 「지금은 쓰지 않음」 표시).
- 확인 기준 대조
  - Release에 스크린 타임 링크 유지: 대표 결정으로 반대가 됨. 빌드 418 링크 0, 엔타이틀먼트 0.
  - 미승인에서 오류·빈 상태 없이 수면 생성: Release는 늘 이 길이다. 단위 시험 통과, 실기기 하룻밤 확인 안 함.
  - 워치 없는 밤의 수면 구간·근거 기록: 패키지 `PhoneSleepScoreTests` 9건·`SleepProvenanceTests` 5건 통과(2026-12-14), 앱 전체 단위 시험 3,534건 실패 0.
  - 권한 화면 앱 사용시간 줄: Debug 빌드에서만 보임.
- 남은 것·확인 필요: 워치 없이 하룻밤 지난 실기기 확인(`test.md` `## 실기기 확인 목록` 아이폰 11 SLP1210A01).
