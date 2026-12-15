# 지금 상태·다음 순서·이어가기 (2026-12-14 기준)

남은 항목 자체는 `test.md` `## 남은 작업`(영역별 색인·요청 상세)과 `## 실기기 확인 목록`(기기별 손 순서)이 정본입니다. 이 문서는 다음 개발 AI가 바로 이어 갈 수 있게 지금 상태·순서·인계 절차를 한곳에 둡니다. 숫자와 상태는 이 날의 것이므로 시작할 때 `git log`·`test.md`로 다시 확인합니다.

## 0. 이어가기 프롬프트

새 세션(다른 모델·다른 AI 포함)에 아래 글을 그대로 붙여 넣습니다.

```text
너는 BOKKI Plan(저장소 「Taption Plan」, iOS SwiftUI 앱 + Cloudflare Worker 중계 서버)의 개발을 이어받는다.
모든 응답·보고·문서·커밋 메시지는 한국어로 쓴다. 대표에게 물을 때는 AskUserQuestion 객관식으로, 추천을 첫째에 「(추천)」으로 둔다.

1. 시작
   - `git pull --rebase`, `git status --short --branch`, `git log --oneline -10`.
   - `AGENTS.md`를 처음부터 끝까지 읽는다(규칙의 정본). `CLAUDE.md`·`DEVELOPMENT.md`는 필요한 절만.
   - `pickle-bridge/inbox/`에서 `status: pending` 문서를 확인한다(`AGENTS.md` 12절).
   - 이 문서(`docs/NEXT_PLAN.md`) 1~3절, `test.md` `## 남은 작업` 색인을 읽는다. 검증 기록·`test_ARCHIVE.md`는 요청 ID로만 찾는다(`rg -n -C 3 '<ID>' test.md`).
2. 고를 일
   - 대표가 따로 시킨 일이 없으면 이 문서 2절 순서의 첫 항목부터 한다. **여행 기본 전제(대표 결정 2026-12-15)**: 큰 틀은 무조건 AI와 대화하며 계획 → 앱에서 보여주고 세부 다듬기. 지금은 구조·성능 남은 코드(`docs/ARCHITECTURE.md` 5-2절: `try?` 정리·탈출구 축소·고정 시간 시험 개선·`RVW1124A01 M7` 등) 또는 실기기 확인(`test.md` 실기기 목록). 정확도 코드(B1·B3·C5·C2·A3·A4·D2~D5), 여행 가계부 이식(U1·U2·U5·U10·U6·U3·U4·U7, TRP1215A01~A06), AI 여행 연결 v2 전체(TAR1215A01·TAR1215A02), 여행 확정 시안 ①~⑥(MRG1206A02·TUX1215A01~A03), 크레딧 감시 콘솔 레버·2-2~2-4(CRD1215A01), 홈 개선 A안(HUX1215A01), 구조·성능 1순위 코드(PRF1215A01)는 완료되었고 중계 서버 배포(D2·D3·`paymentMethod`·`TAR1215A01~A02`·`CRD1215A01` cron, 대표 몫)가 남았다.
   - 새 일은 영문·숫자 10자리 요청 ID(예: `ABC1215A01`)를 만들어 `test.md` `## 남은 작업`에 한 줄 적고 시작한다.
3. 지켜야 할 것
   - 공개 저장소다. 메일·계정 이름·서버 주소·실제 좌표·실제 가게/동네 이름·기기 번호·키를 코드·문서·커밋에 남기지 않는다. 커밋 전에 diff를 grep한다.
   - 빌드·시험은 `/tmp/taptionplan-xcodebuild.lock`을 mkdir로 잡고 `owner`에 「요청ID pid」를 적은 뒤, 같은 명령 끝에서 자기 잠금만 지운다. 시뮬레이터는 `AGENTS.md` 5절의 전용 기기만 쓴다.
   - 실기기 시험은 아이폰 11 Pro(다른 프로젝트와 같이 씀, 쓰기 전에 대표께 알림)로 한다. 아이폰 18은 대표가 고른 확인에만, 아이패드는 다른 앱과 같이 쓰므로 그 앱 번들은 건드리지 않는다.
   - 동작 코드를 바꾸면 관련 단위 시험 → 전체 `TaptionPlanTests` → `scripts/architecture-metrics.py --check docs/architecture-baseline.json` → `scripts/check-app-engine-import-boundary.sh`까지 통과시킨다. 새 문구는 `scripts/l10n` extract → check(실패 0) → generate.
   - 커밋은 경로를 지정해서 하고, 끝에 `Co-Authored-By` 줄을 붙인다. 커밋과 푸시는 같은 명령에 넣지 않는다.
   - 푸시·TestFlight·서버 배포·외부 테스터 배포는 대표가 채팅에서 지시할 때만 한다. 키·비밀값·계정 로그인·결제·심사 제출은 대표 몫이다.
   - 파일·타입 삭제는 목록과 크기를 보여 대표 승인을 받은 뒤에만 한다. `AGENTS.md` 4절(대표 결정), 6자리 백업 PIN, 백업 형식은 바꾸지 않는다.
   - 화면 배치를 바꾸는 일은 시안을 먼저 보이고 대표가 고른 것만 만든다.
4. 끝낼 때
   - `test.md` `## 검증 기록` 맨 위에 「### ID · 제목 (날짜, 어디서)」로 결과를 적고(확인 안 한 것도 따로), 끝난 요청의 색인 줄·상세를 지운다.
   - 이 문서 1~2절의 상태·순서가 바뀌었으면 고친다.
   - 대표에게 한국어로 짧게 보고하고, 다음 결정이 필요하면 객관식으로 묻는다.
```

## 1. 지금 상태

- main: 2026-12-14~16 문서 후속 점검(DOC1214A02·DOC1214A03)·정확도 C5·C2·A3·A4·D4·D2·D3·D5(ACC1214A03~A07·ACC1215A01)·여행 지갑 U10·공유 방 환불(TRP1215A01·TRP1215A02)·AI 여행 연결 v2 전체(TAR1215A01·TAR1215A02)·여행 확정 시안 ①~⑥ 완료(TUX1215A01~A03)·여행 가계부 U6·U3·U4·U7(TRP1215A03~A06)·크레딧 감시 콘솔 레버/2-2~2-4(CRD1215A01)·홈 개선 A안(HUX1215A01)·구조·성능 1순위 코드(PRF1215A01)·개인 기록 삭제/시즌 팩 메모 진단 기록화 및 진단 시험 보강(TDB1215A01)·모서리 토큰 6곳 및 Watch 확인 큐·공통 규칙 화면·위젯 VoiceOver 현지화(REV1215A01)·REV1117A03 핵심/REV1117A04 나머지/REL1214A01/여행 보간 번역 56곳 전환(REV1215A02)·TestFlight 421(TFB1214A06)까지 반영.
- 앱 빌드: TestFlight 421이 내부 그룹(`TP Taption Plan 내부 테스트`)과 외부 베타 그룹(`TP 지인 테스트`, `APPROVED`·`IN_BETA_TESTING`) 모두에 배포됨(TFB1214A06). B1·B3·C5·C2·A3·A4·D4·D2·D3가 모두 포함됨(D2 `splitRecord`·`setStayPlace`는 서버 배포 후 활성). App Store 정식 출시는 하지 않음.
- 시험(ACC1214A02, 시뮬레이터 한 대): `TaptionPlanTests` 3,541건 실행·통과 3,515·건너뜀 26·실패 0, 구조 지표·엔진 경계 통과.
- 서버: 운영 버전 `930e20be`(SRV1214A02, 크레딧 절약 모드 2-1·`refundOf`), 되돌리기 대상 `0b99a691`. 마이그레이션 0008까지 적용.
- 꺼 둔 것: Apple PCC(`AppleModelEnvironment.isPrivateCloudComputeEnabled = false`), 동행 실시간 위치(위치정보법 검토·신고 전), 푸시 권한(`aps-environment` 없음 — App ID 푸시·APNs 키가 대표 몫).
- 문서: 2026-12-14에 개발 문서 33개를 4개로 합치고(아래 4절), 11월 검증 기록을 `test_ARCHIVE.md`로 옮겼다(DOC1214A01).

## 2. 다음 순서

`test.md` `## 남은 작업`에서 「코드」로 막힌 줄이 정본입니다. 대표가 고른 큰 순서(DEC1214A01·DEC1214A02):

1. **정확도**(`docs/ACCURACY_PLAN.md`): 코드 구현 끝(B1·B3·C5·C2·A3·A4·D2~D5; A2는 2026-12-14 대표 결정으로 건너뜀). B1·B3 원본 재생 확인과 D2·D3 중계 서버 배포(대표 몫)만 남음.
2. **AI-우선 여행 계획·가계부**(대표 결정 2026-12-15: 큰 틀은 AI와 대화 → 앱에서 보고 세부 다듬기):
   - AI 여행 연결 v2 전체(TAR1215A01·TAR1215A02, 서버 배포 전) + 여행 확정 시안 ①~⑥ 전체 코드(TUX1215A01~A03) + 여행 가계부 이식 U10·U6·U3·U4·U7(TRP1215A01~A06) 끝.
   - 다음: 중계 서버 배포(대표 몫) 및 여행 UI 시험·실기기 확인.
3. **크레딧 감시**: 코드 완료(1-1~1-5·2-1~2-4, CRD1215A01). 대표 몫(크레딧 행 입력, `wrangler.local.toml` cron 반영·서버 배포, 맥 과금 키·launchd 등록)만 남음.
4. **홈 개선 시안**(HUX1116A01): 대표 선택 A안 완료(HUX1215A01, B·C·D 보류).
5. **구조·성능**: 첫 그리기·날씨·날짜 전환 코드 완료(PRF1215A01, 실기기 실측 남음). 다음: 배럴 제거(승인 뒤) 또는 5-2절 중간 항목(`docs/ARCHITECTURE.md` 5절).
6. 기기 확인은 기기가 빌 때 끼운다: `test.md` `## 실기기 확인 목록`(아이폰 11 Pro, 쓰기 전 대표께 알림).

대표 결정 대기와 대표 몫(키·배포·계정·법 절차)은 `test.md` `### 대표 결정 대기`·`### 대표 몫`이 정본입니다.

## 3. 인계 절차

규칙은 `AGENTS.md`가 먼저입니다. 근거는 인계문이 아니라 저장소(`test.md`, 커밋)에 둡니다.

넘기는 쪽
1. `git status --short --branch`. 내 파일만 경로로 커밋합니다. 남의 변경은 stash·reset 하지 않습니다.
2. 다른 세션과 같이 고친 파일(`project.pbxproj` 등)은 내 줄만 남긴 내용으로 올립니다(`git hash-object -w` → `git update-index --cacheinfo`).
3. 새 문구는 `extract.py` → 번역 → `check.py` 실패 0까지. `generate.py`와 그 결과 커밋은 메인 세션이 합니다.
4. 구조 지표 `--check` 통과, `test.md`에 새 줄로 기록(옛 줄을 「통과」로 고치지 않음), 손으로 볼 것은 실기기 목록에.
5. 내 빌드 잠금·기기 잠금만 `owner`로 확인하고 지웁니다. 임시 시험 클래스·원본 사본·내려받은 로그를 지웁니다.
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
| `docs/TESTFLIGHT.md`·`docs/APP_STORE_REVIEW_NOTES.md` | 배포·심사 |
| `docs/archive/` | 지난 설계 자료(읽지 않음) |
