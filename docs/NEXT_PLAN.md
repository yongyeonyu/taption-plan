# 지금 상태·다음 순서·이어가기 (2026-12-31 확인)

[남은 작업과 실기기 확인 목록](../test.md)이 정본입니다. 이 문서는 다음 작업의 순서와 합격 기준을 정리합니다. Git, 기기와 배포 상태는 시작할 때 다시 확인합니다.

## 0. 이어가기 프롬프트

```text
BOKKI Plan 개발을 이어가 줘. 모든 응답과 문서는 한국어로 작성해. 저장소 /Users/u_mo_c/Documents/BOKKI Plan에서 git status --short --branch, git log --oneline -5, AGENTS.md, docs/NEXT_PLAN.md 1~2절, test.md 남은 작업 색인과 실기기 확인 목록부터 확인해. 기존 변경과 자료는 보존해.

[기준 상태 (2026-12-31)]
- 내부 TestFlight 1.0 (443) 배포 완료. 시즌 의상·새해 목표·자연어 검색·결제 알림·WBS 연동과 운영 제보 개선을 반영했다. 새해 5판·설날 3판·정월대보름 1판·벚꽃 1판은 운영 목록에서 확인했다. 443 실기기 설치와 시즌별 실제 표시를 따로 확인한다.
- 내부 TestFlight 1.0 (442)는 행동 시간·연속 질문 검색, 겨울 시즌팩 2판, 첫 지도 로딩·장소도감·Google 캘린더 안내 개선을 포함한다. 12월 29~30일 11 Pro에서 442 설치, 기존 시간표, 어제→오늘 및 최근 7일 수면 조건, 두 식사 조건의 구분, 지도 로딩, 새해 2판 적용을 확인했다. 실제 식사 두 조건은 모두 결과가 없었다. QAT1229A01의 로컬 수정본으로 종료 분·아이콘 경계·권한·지도 신호를 실기기에서 다시 확인해야 한다. Mac 운영 콘솔의 선택 배포 절차는 tools/admin-console/README.md에 있다.
- 12월 27일 08:47 KST 앱 1.0 (436)과 일회성 Pro의 심사가 접수됐다. 승인 후 자동 출시 설정이다. 재제출 전에 Apple 상태와 새 메시지 유무를 먼저 확인한다.
- 완료: DEV1223A01(조사 교정·날짜 전환/영상 개선·경로 진단), TFB1223A01(431 배포), BYO1223A01·BYO1224A01·BYO1224A02(BOKKI BYOA 정식 위임 연결·쓰기 승인 규칙·깨우기 SQLite 전체 기간 조회·피클 /browser/plan 한국어 안내·Release IPA App Attest production 서명 검증), CIF1224A01(원격 CI 51470619551 5/5 통과), TRV1226A01(여행 UI 단일 스위치 TravelFeature.isEnabled = false 비활성화, 데이터 보존, iOS Debug 빌드·시뮬레이터 204/204 통과), ADM1226A01(맥 운영 콘솔 9개 탭 실검증 및 심볼릭 링크/host 폴백 버그 2건 수정, 74/74 통과).
- 외장 빌드 볼륨의 실제 마운트·여유 공간과 공용 잠금을 확인한 뒤 빌드한다.

[우선순위]
1. 최신 main HEAD 커밋의 원격 GitHub Actions CI 통과 여부를 먼저 확인하고 실패한 작업이 있으면 원인 수정 후 재검증해.
2. 기기 인계 후 설치된 Plan·BYOA 버전을 확인한 뒤 기존 위임을 유지한 채 합성 질문으로 AI 왕복을 확인한다. 신규 승인·취소·자동 복귀와 권한·기한 변경은 별도 시험 환경에서 확인한다.
3. iPhone 11 Pro의 본앱 442와 별도 Plan Check의 기존 자료를 보존한다. docs/CHAT_QUESTION_AUDIT.md 실장부 질문표, 데이터 보호 닫기·터치·숫자 패드, 12월 21일 지도·경로, 음성 입력 경로 분리(기본 음성 메모 무음 제보), 날짜 전환 100ms·영상 인코딩을 순서대로 확인해.
4. 맥 운영 콘솔 청구 키 6종(AWS·ElevenLabs·Deepgram·PostHog·Atlas·Algolia)은 대표 필요 시 API 키 탭에 등록해 credits-sync.mjs 자동 수집을 켠다.

별도 지시 없이 파일 삭제, 서버 배포, 새 TestFlight 업로드, 심사 제출은 하지 마. 여행 UI는 대표 지시 전까지 TravelFeature.isEnabled = false를 유지해.
```

## 1. 지금 상태

2026-12-26 기준으로 `18110f1e`의 원격 CI [`51955699061`](https://github.com/yongyeonyu/taption-plan/actions/runs/51955699061) **5/5 통과**를 확인했다. 이 커밋은 `TRV1226A01`(여행 UI 비활성화)·`ADM1226A01`(맥 운영 콘솔 실검증·수정)·`DOC1226A01`(문서 갱신)을 반영했다.

| 영역 | 확인한 결과 | 남은 판단 |
| --- | --- | --- |
| 심사 · TFB1227A04 | 436와 기존 비소모성 Pro 모두 심사 대기. 18개 언어 설명과 한·영 영상·화면 및 헤더, Apple 날씨 출처 실기기 증빙 첨부 완료. | 승인·공개 상태와 새 심사 피드백 확인. |
| 내부 배포 · TFB1230A01 | [TestFlight 1.0 (443)](TESTFLIGHT.md) VALID·내부 그룹·테스터 1명 확인. | 443 실기기 다운로드·시즌 표시와 앱 간 승인, 기기 간 암호화 백업·복원, 날짜 전환 성능 확인. |
| 이전 배포 · TFB1227A02 | [TestFlight 1.0 (434)](TESTFLIGHT.md) VALID·미만료·내부 그룹 연결·테스터 1명 확인. | 실기기에서 사용자 지정 위치 아이콘 및 BYOA 동작 확인 대기. |
| 이전 배포와 기기 · TFB1227A01 | [TestFlight 1.0 (433)](TESTFLIGHT.md) 내부 그룹 연결·테스터 1명·운영 App Attest 서명 확인. 아이폰 18 Pro Max에서 위임 화면 유지·취소·재진입 확인. | 실제 위임·명령 결과는 `test.md` BYO1227A01 참조. |
| 외부 AI · BYO1223A01~BYO1224A02 | 단일 입구 BOKKI BYOA, SDK `1.0.0` 고정, 기본 `.write` 권한, 쓰기/승인 규칙(`AGENTS.md` 4절), 깨우기 SQLite 전체 기간 조회(`query_device_records`·`get_device_query_result`, 좌표 `422` 차단), 피클 `/browser/plan` 주요 도구 30개 한국어 안내·`empty` 안내 반영. 서버 649/649·CI 5/5 통과. | BYO1226A02 운영 배포 완료(BYOA `a5540676`, Plan `0bdf8605` 각 100%). 인증 챌린지와 접근 제한 확인. `iPhone 18` 실기기 왕복, 피클·Claude·ChatGPT·Gemini 실계정 검증 대기. |
| 여행 UI · TRV1226A01 | 대표 지시로 `TravelFeature.isEnabled = false` 단일 가역 스위치 적용(홈 단추·여행일 판정·여행/여권 시트·자동 열기·메뉴 여권·가계부 여행 장부·여행 알림 단축어 비표시). 기존 데이터·백업 호환 보존. iOS Debug 빌드·시뮬레이터 204/204 통과. | 실기기 눈 확인 대기. 재활성화 지시 시 `true`로 복귀. |
| 맥 운영 대시보드 · ADM1226A01 | `tools/admin-console` 9개 탭 실서버(`trip.bokkiyaw.com`) 읽기 전용·연습 E2E 통과, 단위 시험 74/74 통과. 심볼릭 링크 `build` 위 Python 3.15 `mkdir` 실패(`build_trip_pack.py`·`build_bpack.py`) 및 `credits-sync.mjs` CLI `host` 폴백 수정. | `/Volumes/TaptionPlanBuild` 재마운트 필요(미마운트 시 `ADMIN_CONSOLE_BUILD_ROOT=/tmp/bokki-admin`). 청구 키 6종 미등록. |
| 원격 CI · CIF1224A01 | `SensorTimelineRefreshTests` 배경 역지오코딩 경쟁 차단(`hasCustomLookup` 가드 + `makeHarness` 캐시 초기화). 로컬 13/13·원격 CI `51470619551` 5/5 통과. | `CIF1226A01`에서 `18110f1e` CI 5/5 성공 확인. 앱 단위 시험 27건 건너뜀. |
| 질문 해석·복원 · QRY1222A02~06 | [한국어 질문 시험](CHAT_QUESTION_AUDIT.md) 합성 10,000건 처리 경로 일치. 11 Pro 별도 Plan Check에 12월 사본 복원, 월 수입·지출 대조 완료. | 실제 장부 거래별 전수 대조·후속 질문·조사 교정(KOR1222A01) 실기기 확인 미완료. |
| 데이터 보호·지도·음성 · CLR/PIN/CLS/RTE/MIC1223A01 | 대비 개선·닫기 시트·숫자 입력 시뮬레이터 통과. 12월 21일 복원본 위치 변경 4쌍 연속성 제외 확인. 음성 권한 허용 상태에서 무음/1110 발생(기본 음성 메모도 무음 제보). | 실기기 직접 터치·원본 지도 대조·정상 입력 확보 후 전사/답변 대조 미검증. |
| 속도 · OPT1222A01 | `DEV1223A01` 개선 반영 완료(이전 11 Pro 합성 측정: 첫 방문 평균 163.2ms, 재방문 97.8ms, 12초 영상 평균 7.510초 중 인코더 대기 2.235초). | 실자료 기준 100ms 목표 및 실제 하루 재생·영상 저장·사진 앱 재생 확인 대기. |

## 2. 다음 순서

1. **작업 환경과 CI**. `git rev-parse HEAD`와 `git rev-parse origin/main`을 대조하고 `gh run list --branch main --commit "$(git rev-parse HEAD)"`로 최신 커밋 CI를 확인한다. `/Volumes/TaptionPlanBuild` 마운트 여부와 빌드·기기 잠금(`/tmp/taptionplan-xcodebuild.lock`)을 먼저 점검한다.
2. 기기 인계 후 설치된 Plan·BYOA 버전을 확인한 뒤 기존 위임을 유지한 채 합성 질문으로 AI 왕복을 확인한다. 신규 승인·취소·자동 복귀와 권한·기한 변경은 별도 시험 환경에서 확인한다.
3. **마이크 없이 가능한 11 Pro 확인**. TestFlight 442와 별도 Plan Check의 복원 자료를 보존한다. [실장부 질문표](CHAT_QUESTION_AUDIT.md) 대조, 데이터 보호 닫기·재진입·아래로 쓸기·복원 숫자 패드 직접 터치 확인.
4. **지도·방문일·영상·음성**. 12월 21일 430 원본과 복원본 대조, 한글 방문일 검색·날짜 전환·하루 재생/저장/사진 앱 재생, 날씨 알약·미확인 원·카운터 간격 확인. 음성은 [입력 경로별 확인 절차](../DEVELOPMENT.md)로 정상 신호 확보 후 전사와 답변 대조.
5. **성능 재측정**. 동일 조건으로 날짜 전환 100ms 목표(첫 방문·재방문)와 영상 인코딩 병목 재측정.
6. **운영 콘솔·나머지 작업**. 필요 시 청구 키 6종을 `tools/admin-console` API 키 탭에 등록해 `credits-sync.mjs` 자동 수집을 켜고, [요청 색인](../test.md) 열린 ID를 순서대로 처리한다. 여행 UI는 대표 재활성화 지시 전까지 `TravelFeature.isEnabled = false`를 유지한다.

## 3. 인계 절차

규칙은 `AGENTS.md`가 먼저입니다. 근거는 인계문이 아니라 저장소(`test.md`, 커밋)에 둡니다.

넘기는 쪽
1. `git status --short --branch`. 내 파일만 경로로 커밋합니다. 남의 변경은 stash·reset 하지 않습니다.
2. 다른 세션과 같이 고친 파일(`project.pbxproj` 등)은 내 줄만 남긴 내용으로 올립니다(`git hash-object -w` → `git update-index --cacheinfo`).
3. 새 문구는 `extract.py` → 번역 → `check.py` 실패 0까지. `generate.py`와 그 결과 커밋은 메인 세션이 합니다.
4. 구조 지표 `--check` 통과, `test.md`에 새 줄로 기록(옛 줄을 「통과」로 고치지 않음), 손으로 볼 것은 실기기 목록에.
5. 내 빌드 잠금·기기 잠금만 `owner`로 확인하고 지웁니다. 임시 산출물은 목록과 크기를 제시하고 대표가 승인한 항목만 정리합니다.
6. 다른 세션은 브랜치·커밋 해시·범위를 메인 세션에 알리고, 메인 세션이 diff 검토·개인정보 grep 뒤 `--no-ff`로 합칩니다. 푸시는 메인 세션이 대표 지시로만 합니다.
7. 인계문은 메인에 붙여 넣을 글로: ① 지금 상태(브랜치·마지막 커밋, TestFlight 번호, 배포 안 된 서버 변경) ② 들어간 것(ID·커밋·근거) ③ 받는 쪽이 돌릴 명령과 기대 결과 ④ 확인 안 한 것.

받는 쪽
- `git status`·`git log --oneline -5`로 인계문 숫자를 다시 봅니다. 요청마다 `rg -n -C 3 '<ID>' test.md`.
- 인계문 ③을 깨끗한 트리에서 돌려 `test.md`에 새 줄로 남기고, 대표 결정은 객관식으로 묻습니다.

같은 폴더·기기·외부 상태
- TestFlight 아카이브 전에는 같은 폴더 세션과 「곧 시작」·「깨끗함」을 주고받습니다. TestFlight는 `docs/TESTFLIGHT.md`.
- 서버 배포는 대표 지시가 있을 때 `wrangler.local.toml`로 하고, 배포 버전·되돌리기 대상을 기록합니다(주소·계정은 거름).
- 대표 기기 로그로 판정을 다시 돌릴 때는 커밋하지 않는 임시 시험으로 하고 좌표·가게 이름은 출력하지 않습니다.

## 4. 문서 지도

| 문서 | 담는 것 |
| --- | --- |
| `AGENTS.md` | 규칙(정본). 4절은 대표 결정 |
| `DEVELOPMENT.md` | 소스 경계·데이터 계약·검증 명령·함정 |
| `test.md` | 남은 작업·실기기 확인 목록·12월 검증 기록 |
| `test_ARCHIVE.md` | 2026-12-01 이전 검증 기록(읽기 전용) |
| `docs/ARCHITECTURE.md` | 구조·패키지·데이터 경로·성능 수치·결정 기록·남은 구조 일 |
| `docs/AI_SERVER_PLAN.md` | AI 경로·서버 모듈·크레딧 감시·Apple 모델·받아쓰기·공통 규칙 |
| `docs/TRAVEL_PLAN.md` | 여행 모드 컨셉·코스·정산 이식·AI 가져오기·여행/시즌 팩·동행 위치 |
| `docs/ACCURACY_PLAN.md` | 분류 정확도 제안과 진행 |
| `DESIGN.md`·`docs/DESIGN_NOTES.md` | 디자인 규칙 / 화면별 남은 것·스타일 통일·참고 원칙 |
| `docs/ACTIVITY_RELAY_API.md`·`docs/TRIP_RELAY_API.md`·`docs/TRIP_SHARE_PROTOCOL.md`·`docs/AI_ASSISTANT_GUIDE.md` | 규격 |
| `docs/CHAT_QUESTION_AUDIT.md` | 한국어 질문 예시·합성 시험과 실장부 대조 기준 |
| `docs/TESTFLIGHT.md`·`docs/APP_STORE_REVIEW_NOTES.md` | 배포·심사 |
| `docs/archive/` | 지난 설계 자료(읽지 않음) |
