# TestFlight 자동 배포

2026-12-31 빌드 443(TFB1230A01) 내부 배포 완료. VALID·IN_BETA_TESTING, 내부 그룹에서 443과 테스터 1명 확인. 아카이브·IPA 제품 5개와 운영 서명, 기본 제공 겨울 팩 파일 54개 대조 완료. 436과 Pro의 심사 대기 및 승인 후 자동 출시 설정 유지.

2026-12-29 빌드 442(TFB1229A01) 내부 배포 완료. 19:09 KST VALID·IN_BETA_TESTING, 내부 그룹과 테스터 1명 노출, 5개 제품 번들과 겨울 시즌팩 원본 22개 일치 확인. 436과 Pro의 심사 대기 및 승인 후 자동 출시 설정 유지.

2026-12-29 빌드 441(TFB1228A03) 내부 배포 완료. 01:22 KST VALID·내부 그룹·테스터 1명과 IPA 5개 번들 확인. 436과 Pro 심사 대기 및 승인 후 자동 출시 설정 유지.

2026-12-28 빌드 440(TFB1228A02) 내부 배포 완료. 15:31 KST VALID·내부 그룹·테스터 1명, 5개 번들과 BYOA 공유 키체인·운영 서명 설정 확인. 심사 대상은 436과 Pro로 유지한다.

같은 날 439(TFB1228A01)와 BYOA 31 내부 배포 완료. 앱 간 승인과 실제 명령 검증은 440 기준으로 진행한다.

2026-12-27 빌드 437(`TFB1227A05`) 내부 배포 완료. PIN 서버 오류 구분과 날짜·재생 계산 개선. 아카이브와 IPA 모두 5개 번들 일치. 16:22 KST VALID·미만료·내부 그룹·테스터 1명 확인. 심사 중인 앱 436과 Pro, 승인 후 자동 출시 설정 유지.

2026-12-27 빌드 436(`TFB1227A04`) 내부 그룹 연결과 테스터 1명 확인. 435 심사를 회수하고 436과 Pro로 교체했다. 08:48 KST 앱·Pro·헤더 심사 대기, 승인 후 자동 출시 확인.

2026-12-27 빌드 435(`TFB1227A03`) 내부 배포 완료. 기본 기록·백업 보호와 Pro 구매·복원 안내를 개선하고 여행 계획을 제외했다. 아카이브·IPA 5개 제품 모두 1.0 (435). 07:30 KST 재조회에서 `VALID`·미만료·내부 그룹 연결·테스터 1명을 확인했다. 07:39 KST 앱 1.0과 기존 일회성 Pro 심사를 함께 접수했고 둘 다 `WAITING_FOR_REVIEW`다. 승인 후 자동 출시 설정 유지. 외부 베타 배포나 앱 공개를 뜻하지 않는다. 근거는 [검증 기록](../test.md)의 `RLS1227A01`과 `TFB1227A03`에 있다.

2026-12-27 빌드 434(`TFB1227A02`) 내부 배포 완료. 코드 리뷰 수정과 사용자 지정 위치 아이콘 20개를 반영했다. 아카이브·IPA 5개 제품 모두 1.0 (434), 운영 App Attest 및 연결 설정 확인. 04:10 KST Apple 재조회에서 `VALID`·미만료·내부 그룹 연결·테스터 1명을 확인했다. 외부 베타는 변경하지 않았고 434 실기기 검증은 남아 있다.

2026-12-27 빌드 433(`TFB1227A01`) 내부 배포 완료. 5개 번들 433, 운영 App Attest 및 BYOA 호스트 일치, Apple 처리 `VALID`·내부 그룹 연결·테스터 1명 확인. 아이폰 18 Pro Max에서 기존 관리 등록과 위임 화면 유지·취소·재진입을 확인했다. 자세한 결과는 `test.md` BYO1227A01 참조.

2026-12-26 빌드 432(`TFB1226A01`) 내부 TestFlight 배포 완료. 아카이브와 IPA의 제품 번들 5개가 모두 432이며 App Store Connect에서 `VALID`·미만료·내부 그룹 연결·테스터 1명을 확인했다. 외부 베타 심사는 이번 배포 범위에 포함하지 않았다.

앱 서명의 App Attest 값은 `production`이며 프로파일 허용 목록에 `production`이 있다. 기존 검사기는 프로파일 배열을 문자열과 비교해 미충족으로 표시했다. 별도로 서명과 프로파일 원본, BYOA 활성화 및 운영 호스트 일치를 검증했다. 실제 기기 연결 결과는 `test.md`의 TFB1226A01에 기록한다.

2026-12-24~26 기준(`BYO1224A02`): Apple Developer Portal에서 `com.taption.plan` App Attest 활성화·배포 프로파일 재발급을 마친 뒤, 로컬 `--no-upload --no-bump` Release 배포 `TaptionPlan.ipa`(`build 431` 유지)에서 `codesign --verify --deep --strict`, `com.apple.developer.devicecheck.appattest-environment = production`, `get-task-allow = false`, `beta-reports-active = true`, `PlanBYOADeviceEnabled = true`, `PlanBYOADeviceHost` 30자 주입, 5개 제품 번들 일치를 검증했다. 당시 배포본은 431이었다.

2026-12-23 빌드 431(`TFB1223A01`, 소스 `5ed35905`·번호 `15199019`)은 1.0 내부·외부 베타 배포 완료. 아카이브·IPA 5개 번들 모두 431, Apple 처리 `VALID`, 내부 테스터 1명 노출, 외부 `TP 지인 테스트` 연결과 `APPROVED`·`IN_BETA_TESTING` 재조회 완료. BYOA 기기 연결·호스트·운영 App Attest는 430과 동일하게 미충족이며, 실기기 431 설치·체험은 미검증이다.

2026-12-23 기준으로 11 Pro에서 430을 보존하고 별도 Debug 앱 Plan Check로 12월 백업 사본을 복원했다. 장부 월 수입·지출을 대조했다. 아래에서 제거했다고 적은 앱은 이전 합성 성능 측정용이다. 질문 해석·지도 범위·데이터 보호·음성 변경은 430에 포함되지 않았다. [후속 검증 순서](NEXT_PLAN.md)를 따른다.

2026-12-22 11 Pro에서 430을 유지한 채 별도 앱으로 합성 성능을 측정했다. 측정 앱 제거 후 430 설치·실행을 재확인했다. OPT1222A01 변경은 430에 포함되지 않았다.

2026-12-21 11 Pro에서 TestFlight 430 첫 실행, 날짜 전환·하루 재생, 도시 영상 저장과 사진 앱 재생을 확인했다. 실제 하루 경로 저장과 방문일 채팅 결과는 미검증이다. 자세한 제한은 `test.md`의 VER1221A01에 기록했다.

2026-12-21 빌드 430(`TFB1221A03`)은 1.0 내부·외부 베타 배포 완료. Apple 처리 `VALID`, 내부 테스터 1명 노출, 외부 TP 지인 테스트 연결과 `APPROVED`·`IN_BETA_TESTING`을 재조회했다. BYOA 실계정용 기기 연결과 운영 App Attest 조건은 미충족이다.

2026-12-21 빌드 429(`TFB1221A02`)는 1.0 내부·외부 베타 배포를 완료했다. 내부 보고서에서 `VALID`·그룹 연결·테스터 1명 노출을 확인했다. 외부 TP 지인 테스트 연결과 베타 심사 `APPROVED`·`IN_BETA_TESTING`도 재조회했다.

`release.sh`는 빌드 잠금을 스스로 잡지 않는다. 빌드 잠금 `/tmp/taptionplan-xcodebuild.lock`(`mkdir` 뒤 `owner`에 「요청ID pid」) 안에서 돌리고 끝나면 같은 명령 끝에서 자기 잠금만 지운다(`AGENTS.md` 5절). 요청 ID는 `--request-id`로 정해 주고, 결과는 `test.md` `## 검증 기록`에 `TFB<MMDD>A<번호>` 절로 남긴다.

## 트리거

| 사용자 요청 | 실행 |
| --- | --- |
| 테스트플라이트 연결해서 빌드업해(「올려」「빌드업」) | `bash scripts/testflight/release.sh --yes --request-id TFB<MMDD>A<번호>` |
| 사전 점검만 | `bash scripts/testflight/release.sh --preflight` |
| 업로드 없이 산출물까지만 | `bash scripts/testflight/release.sh --no-upload` |
| 이미 올린 빌드 재확인 | `bash scripts/testflight/verify.sh --build <번호>` |
| 외부 테스터에게도(대표가 「베타테스터」「외부」라 할 때만) | 아래 「외부 테스트」 |

`release.sh`는 확인 질문에서 Enter를 기다린다. 무인 실행이면 `--yes`(`-y`)를 붙인다.

### release.sh 옵션

| 옵션 | 뜻 |
| --- | --- |
| `--preflight` | 1/9 사전 점검만 |
| `--no-upload` | 6/9 산출물 검증까지만 |
| `--build-number N` | 다음 번호 대신 N으로 올린다(현재보다 크고 ASC에 없어야 함) |
| `--no-bump` | 빌드 번호를 바꾸지 않는다(이미 올린 번들 재확인용) |
| `--reuse-archive PATH` | 2/9(번호 증가)와 4/9(아카이브)를 건너뛰고 그 `.xcarchive`로 익스포트·업로드만 다시 한다(업로드 실패 재시도용) |
| `--with-tests` | 3/9에서 `TaptionPlanTests`를 돌린다 |
| `--allow-dirty` | 작업 트리가 깨끗하지 않아도 진행한다. 평소에는 쓰지 않는다 |
| `--request-id ID` | 로그 폴더 이름. 없으면 `TFB<MMDD>A<일련번호>`를 스스로 붙인다 |
| `--yes`, `-y` | 확인 질문 없이 진행 |

## 설정과 인증 정보

`scripts/testflight/config.json`에 비밀이 아닌 값만 둔다: App Store Connect Issuer ID·키 ID, 팀 ID, 앱 번들, 내부 그룹 ID, 제품 다섯의 번들·`Info.plist` 경로, 처리 대기 시간(`processingTimeoutSeconds` 1800초, `pollIntervalSeconds` 20초). 값은 그 파일에서 읽고 문서에 옮겨 적지 않는다.

- 개인키는 저장소 밖 `~/.appstoreconnect/private_keys/AuthKey_<키 ID>.p8`에만 둔다. 키 내용은 출력·커밋하지 않는다.
- 내부 그룹은 「TP Taption Plan 내부 테스트」, 앱 Apple ID는 App Store Connect에서 확인한다.
- 환경변수로 덮어쓸 수 있다: `ASC_API_ISSUER`, `ASC_API_KEY`, `ASC_API_KEY_PATH`, `TESTFLIGHT_GROUP_ID`. CI에서는 키를 파일로 떨어뜨린 뒤 `ASC_API_KEY_PATH`로 지정한다.

## 파일 구성

| 파일 | 역할 |
| --- | --- |
| `scripts/testflight/config.json` | 비밀이 아닌 설정 |
| `scripts/testflight/asc.py` | App Store Connect API 클라이언트(의존성 없음). `preflight`/`builds`(`--limit` 기본 30)/`latest-build`/`wait`/`attach`/`verify`/`groups` |
| `scripts/testflight/release.sh` | 9단계 오케스트레이터 |
| `scripts/testflight/verify.sh` | 업로드된 빌드 재검증. `--build`(기본 ASC 최신), `--request-id`(기본 `VFY<MMDD>A<일련번호>`) |
| `scripts/testflight/external.py` | 외부 그룹 연결·「테스트할 내용」·베타 심사 제출·상태 읽기 |
| `ExportOptions.plist` | 익스포트 설정(`app-store-connect`, automatic) |

`asc.py`는 PyJWT 없이 `openssl dgst -sha256 -sign`으로 ES256 JWT를 만든다. openssl이 주는 DER 서명을 JWT가 요구하는 64바이트 R‖S로 변환한다.

## 실행 흐름 (release.sh)

| 단계 | 내용 | 실패 시 |
| --- | --- | --- |
| 1/9 사전 점검 | Issuer ID·키 ID·개인키·JWT 서명·**JWT 클레임 재확인**·도구·앱 조회·빌드 조회·내부 그룹 + 다섯 `Info.plist` `CFBundleVersion` 일치 + `project.pbxproj` `CURRENT_PROJECT_VERSION` 일치 + 작업 트리 clean | 즉시 중단, 무엇이 다른지 출력 |
| 2/9 빌드 번호 | 현재+1(또는 `--build-number N`)로 다섯 plist + pbxproj 갱신 후 재확인. 숫자·현재보다 큼·ASC에 미존재 검사 | 갱신값을 되읽어 불일치 시 중단 |
| 3/9 테스트 | `--with-tests`일 때만 `TaptionPlanTests`(`-only-testing`, 병렬 끔). 시뮬레이터는 `TEST_SIMULATOR_UDID`, 없으면 사용 가능한 첫 iPhone 시뮬레이터. derived data는 Xcode 기본 위치 | 테스트 실패 로그 경로 출력 |
| 4/9 아카이브 | `xcodebuild archive` (Release, generic/platform=iOS), derived data `build/<요청 ID>-archive-dd`. 기존 `.xcarchive`가 있으면 덮어쓰지 않고 중단 | `archive.log` |
| 5/9 익스포트 | `-exportArchive` + `ExportOptions.plist` | `export.log` |
| 6/9 산출물 검증 | 아카이브와 IPA에서 각각 다섯 제품이 하나씩 있고 모두 목표 번호인지 검사 | 번들 없음·버전 불일치 시 중단 |
| 7/9 업로드 | `xcrun altool --upload-app --apiKey --apiIssuer` | `No errors uploading`/`UPLOAD SUCCEEDED` 미확인 시 중단 |
| 8/9 처리 대기·그룹 연결 | `VALID`까지 폴링(기본 30분, 20초 간격) 후 내부 그룹에 POST | `FAILED`/`INVALID`/시간 초과 시 중단 |
| 9/9 검증 | `VALID` + 그룹 연결 + 테스터 수 > 0을 모두 읽어야 통과 | `verify.log` |

### 산출물의 다섯 번들

`config.json` `app.products`의 다섯 제품이 같은 번호여야 한다: 앱(`com.taption.plan`), 위젯(`.widget`), 공유 확장(`.share`, FLT1119A01), Watch 앱(`.watchkitapp`, `Embed Watch Content`, WCH1105A01), Watch 위젯(`.watchkitapp.widget`). 6/9는 산출물에서 이 다섯을 확인하며 하나라도 없으면 실패한다. 빌드 429는 아카이브와 IPA 양쪽에서 다섯 번들이 모두 429로 확인됐다. 429 이후 1/9·2/9도 설정에서 읽은 제품 수를 표시한다. 목록에 아직 나타나지 않는 동안은 `NOT_VISIBLE_YET`이며, 대기 시간이 끝나면 업로드를 반복하기 전에 빌드 목록과 처리 상태를 재조회한다.

## 검증 기준

1. **설정·인증 참조 정확성** — `release.sh --preflight`의 `issuer_id`·`key_id`·`private_key`·`jwt_signed`·`app_lookup`·`internal_group` 검사.
2. **Issuer ID가 실제로 쓰이는지** — `jwt_claims` 검사가 서명된 토큰을 되읽어 `iss`가 `config.json` 값과 같은지, `kid`·`alg`·`aud`가 맞는지 대조한다.
3. **빌드 성공** — `--no-upload`로 아카이브·익스포트·산출물 번들 버전까지 확인. 다섯 plist와 `project.pbxproj`의 일치는 1/9이 따로 본다.
4. **TestFlight 반영** — `verify.sh --build N` 또는 9/9 단계가 `processingState == VALID`, `buildAttached == true`, `testerCount > 0`을 확인. 보고서는 `build/validation/<요청 ID>/testflight-report.json`(`ok: true`).
5. **개인키 비노출** — `asc.py`는 키를 읽기만 하고 경로·크기만 출력한다. 로그에 `PRIVATE KEY` 블록이 없어야 한다(`grep -c 'PRIVATE KEY' build/validation/<ID>/*.log` → 0).

### 430의 BYOA 확인 결과

2026-12-23에 보관된 430 IPA를 검사했다. `PlanBYOADeviceEnabled`와 `PlanBYOADeviceHost` 설정이 없고 앱 서명과 내장 프로파일 양쪽 모두 운영 App Attest 권한이 없었다. 확인한 로컬 전용 프로파일 3개에도 권한이 없었다. 관리 앱의 Plan 추가 화면까지는 열렸다. 위임 코드 발급과 실제 AI 연결은 확인되지 않았다. 후속 빌드에서는 다음 검사 후 사용자 승인과 쓰기 가능한 연결, 실제 응답 수신을 각각 확인한다.

### BYOA 실계정 시험 전 확인

익스포트한 IPA에서 꺼낸 앱을 대상으로 `python3 scripts/testflight/check-plan-byoa.py "/경로/Payload/TaptionPlan.app"`을 실행한다. 앱 서명 유효성, 번들·프로파일 식별자 일치, 기기 연결 설정과 호스트 형식, 양쪽의 운영 App Attest 권한을 확인한다. 이 검사는 배포 스크립트와 별개다. 호스트 신뢰 여부와 사용자 승인·운영 인증은 따로 확인한다.

## 실패 대응

| 증상 | 원인 | 조치 |
| --- | --- | --- |
| `HTTP 400 ... sort can not be used` | `/v1/apps/{id}/builds`는 sort·filter 미지원 | `asc.py`가 최상위 `/v1/builds`에 `filter[app]`·`sort=-version`을 쓴다(수정됨) |
| `빌드 N을 찾지 못했습니다` | 빌드가 200개를 넘으면 앱 하위 경로 첫 페이지에 최신 빌드가 없다 | 같은 원인. `find_build`가 `filter[version]`으로 정확히 찾고 60초까지 재시도한다(수정됨) |
| `앱을 찾지 못했습니다` | Issuer ID·키가 다른 팀 것 | `config.json`의 `issuerId`/`keyId` 확인 |
| `개인키가 없습니다` | 키 파일 부재 | `~/.appstoreconnect/private_keys/AuthKey_<키 ID>.p8` 배치 |
| `번들 버전이 서로 다릅니다` | 다섯 plist 중 일부만 수정됨 | `--build-number N`으로 다시 실행(전부 덮어씀) |
| `이미 App Store Connect에 있습니다` | 같은 빌드 번호 재사용 | 다른 번호 사용. 번호는 되돌리지 않는다 |
| 번호가 하나 건너뜀 | 손으로 번호를 올려 커밋한 뒤 `release.sh`가 한 번 더 올림(TFB1205A01: 408을 커밋했는데 409로 나감) | 손으로 올리지 않는다. 스크립트가 바꾼 번호만 커밋 |
| `작업 트리가 깨끗하지 않습니다` | 1/9이 clean을 요구 | 내 변경을 먼저 커밋한다. 같은 폴더에 다른 세션이 있으면 그 세션 파일은 건드리지 말고 대표·메인 세션에 알린다 |
| `아카이브가 이미 있습니다` | 같은 요청 ID 재실행 | 새 요청 ID(`--request-id`) |
| `Assets.xcassets: error: Failed to write to CAR` (`BOMStorageCompact ... rename`) | actool이 부분 아카이브 DD에 쓰다 실패(메모리 압박에서 관측) | `rm -rf build/<요청 ID>-archive-dd` 후 같은 명령 재실행. 두 번째 시도에서 성공했다(TFB1024A17) |
| 처리 `FAILED`/`INVALID` | 서명·entitlement·심사 정보 문제 | `upload.log`와 App Store Connect 알림 확인 |
| `HTTP 404 ... There is no resource of type 'builds' with id …` (8/9 그룹 연결) | 업로드는 성공했고 빌드도 `VALID`인데, VALID 직후 ASC의 관계 엔드포인트(`/v1/buildGroups/{id}/relationships/builds`)가 그 빌드를 아직 모른다 | `asc.py attach`가 `retries=10`(2·4·…·18초 ≈ 90초)로 재시도한다(TFB1026A05). 그래도 실패하면 60초마다 `python3 scripts/testflight/asc.py attach --build <번호>` 뒤 `verify.sh --build <번호>`. **다시 업로드하지 않는다** — 같은 번호는 "이미 있습니다"로 막힌다 |
| `testerCount == 0` | 그룹에 테스터 없음 | App Store Connect에서 내부 테스터 추가(대표 몫) |

**소요 시간은 예측하지 않는다.** TFB1026A05~TFB1027A03 다섯 번에서 아카이브가 8~27분, ASC 처리가 1분 46초~13분으로 흔들렸다. 업로드(5.6~6.8초)만 안정적이다. 실행 중에는 작업 트리를 건드리지 않는다 — 1/9이 깨끗한 트리를 요구하고 2/9가 `Info.plist`·`project.pbxproj`를 고친다.

## 로그와 산출물

모든 실행은 `build/validation/<요청 ID>/`에 남는다(`build/`는 gitignore).

```
build/validation/TFB1214A05/
├── release.log              # 전체 실행 로그
├── preflight.json           # 사전 점검 결과
├── archive.log
├── export.log
├── upload.log
├── processing.log
├── attach.log
├── verify.log
├── testflight-report.json   # 검증 보고서
├── TaptionPlan420.xcarchive/
└── export/TaptionPlan.ipa
```

아카이브 derived data `build/<요청 ID>-archive-dd`는 실행마다 하나씩 남는다(2026-12-14에 19개). 다시 만들 수 있는 캐시라 업로드가 끝나면 지워도 된다. 지우는 것은 대표 확인 뒤.

## 외부 테스트(「TP 지인 테스트」)

대표가 「베타테스터」「외부」라고 할 때만 한다. `release.sh`가 내부 그룹까지 끝낸 뒤:

```bash
python3 scripts/testflight/asc.py groups      # 외부 그룹 id 확인
python3 scripts/testflight/external.py --build <번호> --group <외부 그룹 id> --notes "테스트할 내용"
python3 scripts/testflight/external.py --build <번호> --group <외부 그룹 id> --status
```

`external.py`는 외부 그룹 연결 → 「테스트할 내용」(ko) → 베타 앱 심사 제출(이미 있으면 넘김) → 상태(`betaReviewState`·`externalBuildState`·그룹 연결)를 읽는다. `--group`은 `--status`가 아니면 꼭 주고, `--notes`를 빼면 빈 글이 들어간다. 심사가 `APPROVED`이고 `externalBuildState`가 `IN_BETA_TESTING`이어야 외부 테스터에게 보인다. 대기 중이면 `--status`로 다시 읽어 기록한다.

429는 내부 보고서의 `ok: true`·`VALID`·테스터 1명과 외부 `--status`의 `APPROVED`·`IN_BETA_TESTING`·그룹 연결을 각각 확인했다. 업로드 성공만으로 외부 노출을 완료로 기록하지 않는다. 검증 근거는 `build/validation/TFB1221A02/`에 있다.

## 실행 주의

`release.sh`에 시간 제한을 걸지 않고, 오래 걸리면 백그라운드로 돌린다. 2026-11-04에 590초 제한을 걸었다가 익스포트 단계에서 끊겨 번호만 오르고 업로드되지 않은 일이 있다(빌드 270). 결과는 종료 코드와 `testflight-report.json`을 읽은 뒤에 기록한다. 번호는 되돌리지 않으므로 끊긴 번호는 건너뛴다.

App Store 심사 제출(1.0)은 이 흐름 밖이다. 기록과 남은 점검은 `test.md`에서 찾는다.

## 빌드 번호 규칙

`CURRENT_PROJECT_VERSION`과 다섯 제품 `Info.plist`의 `CFBundleVersion`을 모두 같은 값으로 유지한다. `release.sh` 1/9가 소스에서, 6/9가 최종 산출물에서 각각 확인한다.

번호는 손으로 올리지 않는다. 스크립트가 올린 번호는 끝난 뒤 그 파일만 경로로 커밋한다. 스크립트 끝의 안내(`git add -A`)는 따르지 않는다 — 같은 폴더의 다른 세션 파일이 섞인다.

```bash
git add TaptionPlan.xcodeproj/project.pbxproj TaptionPlan/Info.plist TaptionPlanWidget/Info.plist \
  TaptionPlanShare/Info.plist TaptionPlanWatch/Info.plist TaptionPlanWatchWidget/Info.plist
git commit -m "TestFlight <번호> (<요청 ID>)"
```
