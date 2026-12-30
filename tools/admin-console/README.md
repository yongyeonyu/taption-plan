# BOKKI 운영 페이지 (ADM1120A01)

이 Mac에서 운영하는 BOKKI Plan 대시보드입니다. 첫 화면에 **이벤트팩**을 표시합니다. 상단은 **팩 관리 · 제보·로그 · 공지 · 관리**로 구성합니다. 팩 관리에서 이벤트팩과 도시팩을 전환하고 관리에서 가맹점·AI 현황, 크레딧·사용량, 키·설정·초기화를 엽니다. 작업 기록은 화면 아래에 접어 둡니다.

```sh
node tools/admin-console/server.mjs             # 운영 모드
node tools/admin-console/server.mjs --dry-run   # 연습 모드
```

재부팅 뒤 `/Volumes/TaptionPlanBuild`가 마운트되지 않아 `build` 심볼릭 링크가 끊긴 환경에서 도시팩·이벤트팩을 묶을 때는 `ADMIN_CONSOLE_BUILD_ROOT=/tmp/bokki-admin node tools/admin-console/server.mjs`로 임시 출력 경로를 지정한다(`ADM1226A01`). `credits-sync.mjs`는 `config.local.json`이 없거나 `host`가 비어 있으면 `TaptionPlan/AppSecrets.local.xcconfig` → `TaptionPlan/AppSecrets.xcconfig`의 `TRIP_RELAY_HOST`를 자동으로 읽는다.

작업용 사본(worktree)에서 실행해도 서버 주소·wrangler 설정은 원래 저장소의 로컬 파일에서 읽습니다. 실행하면 `http://127.0.0.1:8742/?t=<토큰>` 주소를 터미널에 찍고 브라우저를 엽니다. 끄려면 Ctrl+C. 의존 패키지는 없습니다(Node 20 이상, 팩 묶기에 `python3`).

## 사용자 제보와 PostHog 로그

저장소 루트에서 `node tools/admin-console/server.mjs --reports`를 실행하면 제보·로그 화면이 열립니다. 기존 서버가 열려 있으면 `--port 8745`처럼 비어 있는 포트를 지정합니다. 연습 모드에서는 PostHog에 접속하지 않습니다.

1. 「제보·로그 → PostHog 연결 설정」 또는 「관리 → API 키」에서 Plan 프로젝트 번호(`POSTHOG_PROJECT_ID`)와 조회 키(`POSTHOG_QUERY_API_KEY`)를 각각 저장합니다. [PostHog Query API](https://posthog.com/docs/api/queries)의 Query Read 권한만 Plan 프로젝트에 부여한 서비스 계정을 권장합니다. 앱 수집 키와 청구 키는 사용하지 않습니다.
2. 제보·로그를 다시 열면 최근 7일 동안 사용자가 직접 보낸 진단 로그, 아이콘 요청, 원본 전송 요약이 한국 시각 기준 최신순으로 표시됩니다. 기간은 24시간·7일·30일·90일, 한 쪽은 최대 40건입니다. 개인 키에서도 다음 쪽을 열 수 있도록 마지막 항목의 시각·전송 식별자·이벤트 종류를 기준으로 이어 읽습니다. 「자동 오류」는 앱 오류와 기능 실패를 표시합니다. 「전체 종류」는 사용자 제보와 자동 오류를 함께 표시합니다. 새 항목은 「새로고침」으로 확인합니다.
3. 항목을 펼치면 상세 내용을 조회합니다. 진단 로그는 전송별로 묶고 8조각씩 바이트 수와 SHA-256을 확인해 순서대로 표시합니다. 원본 전송 요약에서는 예정 수량과 실제 받은 묶음·표본 수, 바이트 합계를 대조합니다. 기기에서 일부를 생략한 경우와 서버 수신분이 모자란 경우를 구분합니다. 아이콘 요청에서만 가맹점·요청 메모를 읽습니다. 센서 표본·좌표·방문 장소 원본은 조회하지 않습니다. Mac에서 본문을 파일로 저장하거나 작업 기록에 남기지 않습니다.

## 이벤트팩 미리보기

팩 이름을 펼치면 이 Mac에 있는 해당 판의 그림을 불러옵니다. 화랑·춘향·윤복 중 한 마리를 선택하면 오른쪽 예시 지도에도 그 캐릭터가 나타납니다. 걷기·달리기·잠자기와 낮·밤, 이전 판을 비교할 수 있습니다. 미리보기 선택은 배포할 버전과 기간을 바꾸지 않습니다. 서버 목록을 읽지 못하면 로컬 미리보기만 제공합니다.

지도는 가상의 예시이며 실제 위치나 기록을 읽지 않습니다. 앱에서 뽑은 캐릭터 자세에 각 팩의 그림과 색을 합성하므로 실제 기기의 애니메이션과 차이가 있습니다.

## 팩 검사와 배포 명령

저장소 루트에서 실행합니다. 아래 명령은 운영 목록을 읽고 필요하면 이 Mac에서 파일을 묶습니다. 대시보드를 열지 않아도 됩니다.

```sh
node tools/admin-console/packs.mjs list
node tools/admin-console/packs.mjs city tokyo osaka
node tools/admin-console/packs.mjs event seollal 1 --manifest
node tools/admin-console/packs.mjs event newyear 2 --from 2026-12-29 --until 2027-01-03
node tools/admin-console/packs.mjs period newyear 2 --from 2026-12-29 --until 2027-01-03
```

- `list`로 Mac 원본과 서버 버전을 대조하고 `city`에 올릴 도시 코드만 적습니다. 도시를 생략할 수 없습니다.
- `event`는 신규 버전만 받습니다. 위 예에서 새해 2판이 이미 배포됐다면 `period`로 기간만 확인하거나 바꿉니다. 날짜 대신 `--manifest`로 기본 기간을 지정할 수 있고 `period --pause`로 공개를 멈출 수 있습니다.
- `검사 완료`에서 `plan`의 대상·버전과 기간 또는 도시별 장소 수를 확인합니다. **대표가 해당 배포를 지시한 경우에만** 같은 명령 끝에 `--publish <approval 값>`을 붙입니다. 확인값은 검사한 대상을 대조하는 용도입니다. 입력 파일, 배포 설정, 서버 목록 또는 날짜가 바뀌면 다시 검사합니다.
- `변경 없음`이면 보낼 내용이 없습니다. `배포됨`은 전송한 목록과 서버에서 다시 읽은 목록이 일치한 경우에만 나옵니다. 전송 후 확인이 실패하면 먼저 `list`로 운영 상태를 확인합니다. 같은 목록을 다른 화면이나 Mac에서 동시에 배포하지 마세요. 검색 색인 갱신은 별도 작업입니다.

## 화면 사용법

- **공지**: 지금 올라간 공지(`GET /public/announcements`)를 보고, 새로 쓰거나 고치거나 내립니다. 「미리보기」로 검사를 통과해야 「서버에 올리기」가 켜집니다. 검사·합치기 규칙은 `server/trip-relay/scripts/announce.mjs`와 같고, 그 사이 서버 공지가 바뀌었으면(version이 다르면) 올리지 않습니다.
- **공지 영어 번역**(2026-11-22): 영어 제목·본문 칸이 비어 있으면 「변경 목록에 넣기」 때 한국어 제목·본문을 이 맥의 `claude` 명령(구독 로그인, API 키 불필요, 도구 없음·세션 안 남김)으로 자동 번역해 채웁니다. 「영어로 번역」 단추로 다시 번역할 수 있고, 번역은 고친 뒤 넣을 수 있습니다. 실패하면 영어 칸을 비워 둡니다. 공지 폼에서 최소·최대 빌드와 링크 칸은 뺐습니다(공지 기능이 있는 빌드만 읽으므로 따로 둘 필요가 없음). 보내는 글은 공개할 제목·본문뿐입니다.
- **도시팩**에서 `seed/trip/<도시>/seed.json`에 해당하는 도시를 선택합니다. 「검사」로 변경되는 도시·버전·장소 수를 확인하고 배포합니다. 선택하지 않은 도시와 서버에만 있는 도시는 유지합니다. 변경한 도시는 버전을 올려야 합니다. 장소 파일과 도시별 색인을 먼저 올리고 공개 목록을 마지막에 교체합니다. 연습 모드에서는 빈 목록을 기준으로 검사합니다.
- **이벤트팩**은 앱에 포함하는 `Packages/SeasonPackKit/Sources/SeasonPackKit/Resources/seed/`와 별도 배포용 `seed/season/`에서 `<id>/<version>/manifest.json`을 읽습니다. 두 폴더에서 같은 ID와 버전을 중복 사용하지 않습니다. 서버와 Mac의 버전을 한 줄로 비교하고, 펼치면 해당 버전의 기간과 이미지·음원을 확인할 수 있습니다.
- 정월대보름·벚꽃 1판은 저장소 루트에서 `node tools/season-pack/spring.mjs`로 생성합니다. 미리보기의 소원과 걸음 수, 기념 도장은 가상 예시입니다. 실제 사용자 데이터는 읽지 않으며 소원 조회·걸음 수 연동·도장 저장은 앱 지원이 필요합니다. 공개한 판을 변경할 때는 먼저 생성기의 버전을 올립니다.
- 고양이 옷은 `tools/season-pack/cat-outfits.mjs`에서 그립니다. 위 두 팩을 만든 뒤 루트에서 `node tools/season-pack/dress.mjs`를 실행하면 성탄 3판·새해 5판·설날 3판·정월대보름 1판·벚꽃 1판의 배포용 파일이 만들어집니다. 이 명령으로 운영에 올라가지는 않습니다.
- 옷은 꼬리 쪽이 왼쪽, 목깃이 오른쪽, 발이 아래쪽입니다. 캐릭터별 `slots.accessory.wardrobe`에 `neckEdge`를 `right`로 지정합니다. 이 값이 없는 구판은 몸통만 시계 방향으로 90도 돌립니다. 모자는 머리 방향을 따릅니다. 배포 전에 세 고양이의 걷기·달리기·잠자기를 각각 확인합니다.
- **이벤트팩 배포**는 「검사 및 미리보기」 후 「미리 본 팩 배포」로 진행하거나 바로 해당 버전의 「배포」를 눌러 확인합니다. 공개 설정을 바꾸면 이전 미리보기가 무효가 됩니다. 같은 버전은 다시 올릴 수 없습니다. 「배포 정보 및 내리기」에서 내리면 서버 목록에서만 제외됩니다.
- 배포를 확인하면 상단 막대에 팩 검사·묶기, 파일 전송, 목록 갱신, 이어받기 확인(206), 서버 목록 대조 순으로 진행 단계와 경과 시간이 표시됩니다. 한 칸은 작업 한 단계입니다. 미리보기 후 배포와 기간 변경에서는 필요한 단계만 표시합니다. 마지막 대조가 실패하면 다시 배포하기 전에 「새로 읽기」로 상태를 확인합니다.
- **배포 상태**는 서버 목록을 다시 읽어 확인합니다. 「배포됨」은 해당 버전이 서버 목록에 있다는 뜻입니다. 기기에서 보이는 시점은 공개 기간과 앱의 목록 갱신 시점에 따릅니다. 서버 확인이 지연되면 「새로 읽기」를 누르세요. 「연습 모드」에서는 파일만 묶고 서버와 배포 상태를 바꾸지 않습니다.
- **공개 기간**은 「날짜 지정」에서 시작일과 종료일을 날짜로만 지정합니다. 한국 시간 시작일 00시부터 종료일 00시 직전까지 공개합니다. 12월 29일부터 1월 2일까지 보이려면 시작일은 12월 29일, 종료일은 1월 3일입니다. 여러 기간을 겹치지 않게 추가할 수 있습니다. 이미 배포한 팩은 해당 버전의 「기간 배포」로 기간만 바꿉니다. 시각이 있던 옛 기간은 날짜로 다시 배포할 때만 00시로 바뀝니다.
- **기본 기간과 공개 중지**를 구분합니다. 「기본 기간」은 팩이 정한 연도별 또는 매년 반복되는 기간을 따릅니다. 별도 종료 시각이 없으면 마지막 날까지 포함합니다. 이전 버전의 운영 기간이 모두 끝났으면 새 버전에서 기본 기간을 미리 선택합니다. 공개를 멈추려면 「공개 중지」를 선택하고 기간을 배포합니다.
- **초기화**: 베타 기간용. `초기화` 탭에서 공지 비우기·팩 카탈로그 비우기·기간 지우기를 골라(기본 셋 다) 「미리보기」로 전/후 JSON을 보고, 확인 칸에 `초기화`를 입력해 실행합니다. 실행 직전 공지·카탈로그는 `build/admin-console/reset-<시각>/before-*.json`에 백업(git 제외)되고, 「방금 초기화 되돌리기」가 그 백업을 그대로 다시 올립니다. 미리보기 뒤 서버가 바뀌었으면(409) 올리지 않습니다. R2의 팩 파일은 지우지 않습니다. 기기에 이미 받은 팩·읽음 표시는 앱의 설정 › 모든 데이터 삭제로 지웁니다(콘솔은 기기에 닿지 못합니다).
- **API 키**(KEY1121A01): 아래 「API 키 관리」 참고.
- **설정**: 중계 서버 호스트, R2 버킷, `wrangler.local.toml` 경로. 처음에는 `TaptionPlan/AppSecrets.local.xcconfig`의 `TRIP_RELAY_HOST`와 `server/trip-relay/wrangler.toml`의 버킷을 읽고, 저장하면 `tools/admin-console/config.local.json`(git 제외)에 둡니다.

- **현황**(MER1121A01): 앱 가계부에서 종류를 알 수 없어 통화 기호(₩)로 보인 가맹점의 이름·요청 수·보낸 사람 수를 서버(`GET /merchants/admin`)에서 읽어 표로 보입니다. 서버 운영자 토큰(`CLASSIFIER_ADMIN_TOKEN`)은 이 맥의 API 키 탭에 저장한 값을 쓰고 화면에는 내보내지 않습니다. 서버에 배포·D1 마이그레이션 `0003`이 아직 없으면 그 이유를 화면에 알려 줍니다. 요청이 많은 가맹점은 앱 `TaptionPlan/UI/LedgerMerchantIcon.swift`의 키워드에 등록합니다.

- **AI 현황 · 학습**(AIG1122A01 Step 5): 서버 AI 7일 처리량(내장 AI/외부 에이전트·실패), 학습 기록·오답 노트 수, 가맹점 규칙(후보/승인/폐기)을 봅니다. 4주 추이(오답 노트·학습 기록·백그라운드 일 내장/외부), 크레딧 소진 속도(하루 평균·달 끝 예상·잔액이 버티는 날), 1단 규칙 승격 비율도 봅니다. **운영 레버**로 Pro 주 횟수·Pro 평생 횟수·월 지출 정지선·크레딧 잔액·바닥(QTA1124A01, 옛 하루·월 레버는 서버가 더 읽지 않음), 외부 에이전트를 기다린 뒤 내장 AI로 넘기는 시간(즉시·3·10·30분), 외부 에이전트 먼저, 내장 AI 적극도(바로 반영할 확신도 0.95~0.65)를 바꿉니다(모든 사용자에게 바로 적용, 확인 창). 규칙은 「승인」해야 앱 1단으로 나갑니다. 「야간 학습 지금 돌리기」는 `ai-learning-nightly.mjs`와 같은 일을 하고, 「시험 실행」은 후보를 보여 주기만 합니다. 결과에는 서버 AI가 처리하지 못한 말과 음성을 다시 말한 기록을 꼴별로 센 표와 프롬프트 후보가 함께 나오며, 이것은 보고만 하고 서버에 올리지 않습니다(AIG1126A01). 학습 기록을 풀려면 API 키 탭에 서버와 같은 `AI_LEARNING_KEY`가 있어야 하며, 풀린 내용은 디스크에 쓰지 않습니다(진행 위치만 `ai-learning.state.json`, git 제외). 매일 돌리려면 이 맥의 launchd·cron에 `node tools/admin-console/ai-learning-nightly.mjs`를 걸면 됩니다.

- **크레딧·사용량**(CRD1128A01 1-4·CRD1215A01 2-1~2-4): 「API 사용량」 앞 탭. 이번 달 서버 AI 지출(관문 정본)과 상한 막대, **개입 강도 · 지출 보호 레버**(`server_ai_mode`·주의/절약 기준·하루/월 지출 상한·AWS 크레딧 잔액/바닥·Azure 보조, 저장 전 바뀔 값 미리보기 확인창 — `auto_confidence`는 「AI 현황 · 학습」 탭에서 「바로 반영 기준(확신도)」으로 따로), **AWS 실측 기반 잔액 제안**(48시간 넘은 「낡음」 실측은 정지 해제 불가), 확인 안 한 경고(확인 단추), 서비스별 크레딧 카드(잔여율·실측 출처와 시각·서버 `23:55 UTC 기준`·만료 D-Day·소진 예상·만료 시 남을 금액·0원 과금 잠금), 만료 순서, 크레딧 등록·고치기와 실측 수동 입력.
  - **공급자 자동 동기화(`credits-sync.mjs`)**: 「지금 동기화」 버튼(`POST /api/credits/sync`) 또는 터미널에서 `node tools/admin-console/credits-sync.mjs [--dry-run] [--notify]`로 AWS → ElevenLabs → Deepgram → PostHog → Atlas → Algolia 순으로 실측을 읽어 숫자만 `POST /admin/credits/snapshots`로 올립니다(한 곳이 실패해도 나머지 진행, 키·계정 ID 미전송). `--notify`는 D-30·80% 이상 미확인 경고를 맥 알림(`osascript`, `credits-notified.local.json` 중복 방지)으로 띄웁니다. 하루 1회 자동 실행 plist는 `node tools/admin-console/credits-sync.mjs --print-plist`로 뽑습니다. 읽기 전용 과금 키는 「API 키」 탭의 「크레딧 동기화(이 맥 전용)」 칸에 저장합니다(서버·앱에 올리지 않음).

- **API 사용량**(API1124A01): 외부 API의 오늘 사용량·한도·남은 양·상태를 카드로 봅니다(읽기 전용, 쓰는 단추 없음). 서버 `GET /admin/api-usage`를 이 맥의 `CLASSIFIER_ADMIN_TOKEN`으로 대신 부르고(`GET /api/api-usage`, 60초 캐시, 「새로 읽기」는 바로) 토큰은 브라우저로 내보내지 않습니다. 서버가 센 것만 숫자로 보이고, 셀 수 없는 것은 「확인 불가」와 확인하는 곳, 키·연동이 없는 것은 「미연결」, 표가 아직 없는 것은 「아직 없음」입니다. 80% 이상은 주황·「경고」, 100%는 빨강·「소진」(색과 배지 글자를 함께). 이 탭이 보이고 창이 활성일 때만 60초마다 다시 읽습니다. 한도 숫자는 `server/trip-relay/src/api-limits.js` 한 곳에서 오고, `API 키` 탭의 「오늘 쓴 수」도 같은 응답을 씁니다(값이 없으면 「확인 불가」). AI 공급자(Bedrock·Azure)는 「AI 현황 · 학습」 탭에 있습니다. 그릴 내용을 만드는 함수는 `usage-view.js`입니다.

- **공용 검색 색인**(ALG1124A01): `node tools/admin-console/search-index.mjs public:tokyo:1`은 R2의 `packs/trip/tokyo/1/index.json`(도시 요약)을 색인 `trip_public_v1`에 넣습니다(`/search/admin/public`). 도시 팩 색인과 함께 쓰려면 `tokyo:1 public:tokyo:1`.

- **도시 팩 검색 색인**(SRCH1121A01, 2026-11-23): `node tools/admin-console/search-index.mjs tokyo:1 osaka:1`. 서버 `/search/admin/settings`(색인 설정·동의어)를 먼저 적용하고 도시마다 `/search/admin/index`를 부릅니다. 앱 주인 키 대신 API 키 탭의 `CLASSIFIER_ADMIN_TOKEN`을 씁니다. 팩은 `scripts/trip-pack/build_trip_pack.py seed/trip/<도시>`로 만들어 R2 `packs/trip/<도시>/<판>/`에 먼저 올려야 합니다.

## 바깥으로 열리지 않게
- `127.0.0.1`에만 묶고, `Host` 머리글이 `127.0.0.1:<포트>`·`localhost:<포트>`가 아니면 421(DNS 리바인딩 차단).
- 로그인 대신 실행마다 새로 만드는 토큰. 페이지는 `?t=` 토큰이 맞아야 열리고, API는 `X-Admin-Token` 머리글이 맞아야 답합니다. POST는 JSON만 받아 다른 사이트의 폼 전송을 막고, CORS에는 답하지 않습니다.
- 공지·팩 올리기는 이 맥에 로그인된 `wrangler`(`npx wrangler r2 object put … --remote`)를 그대로 부릅니다.
- API 키 값은 Git에서 제외한 이 Mac의 전용 파일에만 두고, 화면·API·기록에는 원문을 내보내지 않습니다(아래).

## API 키 관리 (KEY1121A01)
「관리」의 `API 키` 탭은 앱과 중계 서버가 쓰는 키를 묶음별로 보여 줍니다. 목록은 `tools/admin-console/keys.mjs`의 `KEY_CATALOG`입니다.

| 묶음 | 키 |
|---|---|
| 제보·로그(Mac 전용) | `POSTHOG_PROJECT_ID` · `POSTHOG_QUERY_API_KEY` |
| 서버 외부 API(10) | `ICN_API_KEY`·`KAC_API_KEY`(항공편), `EX_API_KEY`(고속도로 요금), `TAGO_SERVICE_KEY`(버스), `KAKAO_REST_API_KEY`(장소 검색), `GOOGLE_PLACES_KEY`·`MAPILLARY_TOKEN`·`TOUR_API_KEY`·`UNSPLASH_ACCESS_KEY`·`PEXELS_API_KEY`(사진) |
| 서버 AI·검색(9) | `ALGOLIA_APP_ID`·`ALGOLIA_WRITE_KEY`·`ALGOLIA_SEARCH_KEY`(도시 팩 검색, 없으면 기기 로컬 검색으로 폴백), `VOYAGE_API_KEY`(의미 검색), `AWS_ACCESS_KEY_ID`·`AWS_SECRET_ACCESS_KEY`·`AWS_SESSION_TOKEN`(선택)·`AWS_REGION`·`AWS_BEDROCK_MODEL_ID`(AI 도우미) |
| 서버 내부 시크릿(8) | `APNS_KEY_P8`·`APNS_KEY_ID`·`APNS_TEAM_ID`·`APNS_TOPIC`(푸시), `PIN_PEPPER`, `CLASSIFIER_ADMIN_TOKEN`, `SHARED_RULES_ADMIN_TOKEN`, `SHARED_RULES_PUBLIC_KEY` |
| iOS 앱 키(2, 서버 시크릿 아님) | `KAKAO_NATIVE_APP_KEY`(카카오 지도), `POSTHOG_API_KEY`(진단 업로드) |
| 직접 추가 | 「칸 직접 추가」로 넣는 목록 밖 키 |

- **저장 위치**: 키 원문·만료일·메모는 `tools/admin-console/secrets.local.json`(git 제외, 파일 600, 임시 파일에 쓰고 바꿔 끼움). 일반 설정(호스트·버킷·wrangler 경로)은 지금처럼 `config.local.json`에만 둡니다. 작업용 사본에서 실행해도 원래 저장소의 파일을 씁니다.
- **옛 파일 옮기기**: 처음 판이 쓰던 `~/.bokki-admin-console/keys.json`이 있으면 서버를 켤 때 한 번 옮겨 옵니다(이미 있는 이름은 덮지 않음). 남아 있으면 탭 위에 안내와 「옛 파일에서 옮겨 오기」 버튼이 보입니다. 옛 파일은 지우지 않으니 확인 뒤 직접 지우세요.
- **입력·교체·삭제**: 칸에 붙여 넣고 「저장/교체」. 앞뒤 공백은 지우고, 공백·줄바꿈이 섞인 값은 받지 않습니다(`APNS_KEY_P8`만 `.p8` 내용 전체). 화면에는 `••••` + 끝 4자리만 보이고(12자 미만은 끝도 숨김) 원문은 다시 내려오지 않습니다. 「삭제」는 저장한 값만 지우고 만료일·메모는 남깁니다.
- **서버·앱 반영은 자동으로 하지 않습니다.** `설정` 탭 아래 「서버 시크릿 넣기 명령」에 저장된 wrangler 설정 경로를 붙인 `npx wrangler secret put <KEY> --config "<경로>"`(값 없음)와 복사 버튼이 있습니다. 각 키 카드의 「반영 방법」에는 저장한 값을 화면에 찍지 않고 넘기는 명령도 있습니다:
  ```sh
  node "<저장소>/tools/admin-console/server.mjs" --print-key ICN_API_KEY | npx wrangler secret put ICN_API_KEY --config "<wrangler.local.toml 경로>"
  ```
  `--print-key`는 파이프로 넘길 때만 값을 내보냅니다. 시크릿을 넣으면 Worker가 새 버전이 되므로 대표 승인 뒤에 실행합니다. iOS 앱 키는 `TaptionPlan/AppSecrets.local.xcconfig`에 적고 다시 빌드합니다(화면에는 xcconfig 값이 저장한 값과 같은지/다른지/비었는지만).
- **서버에 들어 있는지**: 「서버 시크릿 이름 읽기」가 `npx wrangler secret list`(이름만)를 불러 키마다 「서버: 들어 있음/없음」을 표시합니다. 읽기만 합니다.
- **사용량**은 세 가지로만 씁니다: 「한도」(코드·README에 적힌 값만: 항공편 서버 하루 400회, 카카오 검색 키마다 하루 500회, 구글 하루 30건, Algolia Secured Key 발급 하루 3,000회), 「확인 불가(콘솔 안내)」(이유와 공급자 화면 위치), 「관리 불필요」(식별자·설정값·내부 토큰). 오늘 쓴 수는 서버 카운터가 있는 키(항공편·카카오·구글·Algolia·TourAPI·도로공사·버스·Voyage)만 「API 사용량」 탭과 같은 값(`12 / 400`)으로 보이고, 서버가 답하지 않거나 카운터가 없는 키는 지금처럼 확인 불가입니다.
- **만료일**: 날짜(그날 끝까지 유효)와 갱신 주기 메모. 만료됨·7일 이내는 빨강, 30일 이내는 주황, 그 밖은 초록. 자동으로 알려 주는 공급자는 없습니다.
- **조심**: `PIN_PEPPER`는 서버 값을 바꾸면 모든 사용자의 PIN이 맞지 않게 됩니다. 기록용으로만 두세요.

## 시험
```sh
node --test tools/admin-console/server.test.mjs
```
가짜 서버 응답과 연습 모드로 공지 올리기·팩 묶기·올리기·내리기, 토큰·Host·JSON 검사를 확인합니다. 실제 R2 업로드는 시험하지 않습니다. API 키 시험은 가짜 값과 임시 파일(`ADMIN_CONSOLE_KEYS`·`ADMIN_CONSOLE_KEYS_LEGACY`)만 쓰고, 응답·기록에 원문이 없는지·파일 권한 600·옛 파일 이전·만료 색 구분·secret put 명령의 경로 따옴표·서버 소스의 `env.*` 키가 목록에 다 있는지를 봅니다.
