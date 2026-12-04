# 데이터 파이프라인 진단과 설계

요청 ID `DPL1024A01` · 2026-10-24 · 대상: `taption-store.sqlite` (센서 원본·기록·확정 요약)

지금 상태(2026-12-04): P0(품질 게이트 G1·G2·G4 계수, `TaptionStoreQuality.swift`)·P1(코덱 1단계, JSON 2통과 제거)·P2 열당 비용 제거(읽기 134.3 → 61.2~68.7ms Debug, 37.3~37.8ms `-O`)는 2026-10-24에 끝나 측정 상세(옛 2절)와 단계 설명을 지웠다(Git 기록 `git log --grep=DPL1024A01`). 남은 것은 표 분리(P2-옛안)·이진 코덱(P3)의 재개 조건, D5·D6이다(`test.md` DPL1024A01 「재개 조건이 될 때만」).

측정 도구: `scripts/pipeline-bench.py` (질의·스키마), `scripts/codec-proxy-bench.swift` (코덱 대리 측정). 이후 판단은 `-O` 값으로 하고 Debug와 `-O`를 섞어 배율을 만들지 않는다. 시작 시간은 코덱 벤치가 아니라 실기기 `repository_local_load`의 `rows`·`read_ms`를 먼저 본다(7절).

---

## 1. 지금 파이프라인

```
수집(iOS)                저장(정본)                         파생                     보관
─────────                ──────────                        ────                     ────
CLLocation 1~15분  ─┐
DeviceMotion 요약   ├─→ SensorReading ─→ readings (60열) ─→ 하루 투영(메모리)  ─→ sealed_days
HealthKit 가져오기  │                     records (JSON body)   지도 캐시(메모리)     월 백업 파일
워치 스냅샷         └─→ raw_events (불변, payload TEXT)                          (암호화·청크)
```

| 단계 | 코드 | 비용 성격 |
| --- | --- | --- |
| 쓰기 | `TaptionStoreV2.appendImmutableReadings` → `TaptionReadingRowCodec.row(for:)` | 행마다 JSON 2통과 + 56열 펼치기(P1에서 JSON 0통과) |
| 읽기 | `loadReadings` → `TaptionReadingRowCodec.reading(from:)` | 행마다 사전 재구성 + JSON 2통과(P1·P2 뒤 JSON 0통과, 사전도 안 만든다) |
| 하루 투영 | 메모리 캐시(디스크 캐시 없음) | 하루 범위 조회 = 그날 행 전부 해독 |
| 확정 요약 | `sealed_days` (LZFSE 압축 BLOB) | 하루 1행, 읽기 드묾 |
| 백업 | `TaptionBackupEngine.export` → 하루씩 읽어 청크 암호화 | 스트리밍(메모리 상한 있음) + 검증 재읽기 1회 |

설계상 좋은 부분은 그대로 둔다. 백업은 이미 하루 단위 스트리밍이고, 원본(`raw_events`)과 사용자 편집(`records`)이 분리돼 있다. 센서 원본(`readings`)에는 톰스톤을 두지 않고 전체 삭제로만 지우며, 기록(`records`)은 `deleted` 열로 톰스톤을 쓴다 — 백업이 원본을 합집합으로 되살리는 규칙과 맞는 선택이다.

---

## 2. 남은 진단

### D5. `day`는 쓰기 시점 달력의 파생값이다

`day` = `YYYYMMDD`를 열 때의 달력(`.autoupdatingCurrent`, `:326-330`)으로 계산해 저장한다(`:216`). 시간대를 옮기면 같은 순간이 다른 `day`로 들어가고, 기존 행은 옛 `day`로 남는다. `dayRanges()`는 이 열로 묶으므로(`:559`) 여행 후 백업 날짜 범위가 겹치거나 비게 된다. 읽기는 `ts` 기준이라 지도는 무사하지만, **파생값을 정본처럼 저장한 것이 원인**이다.

### D6. 호출부가 없는 데이터 경로가 있다

`allReadings()`와 `backupDateRanges()`는 **앱**에서 부르는 곳이 없다. `allReadingsForMigration()`은 보관 저장소 래퍼(`SensorDataServices.swift:941-943`)에서만 쓰인다. `day_ranges`의 5.08× 개선이 매력적으로 보이는 이유가 이 죽은 경로다.

**정정(2026-10-24) — "호출부 0곳"은 앱 기준이고, 둘 다 그냥 지우면 안 된다.**

| 함수 | 실제 호출부 | 지우면 |
| --- | --- | --- |
| `allReadings()` (`SensorDataServices.swift:435`) | 앱 0곳, **테스트 4곳**(`SensorDayStoreTests.swift:811·852·886·938`) | 테스트 4개를 다른 경로로 고쳐야 한다 |
| `backupDateRanges()` (`:428`) | **아무 데도 없음** | `store.dayRanges()`의 유일한 호출자가 사라져 **P0의 G4(`store_day_drift`) 계측이 죽는다** |

`backupDateRanges()`는 `store.dayRanges()`를 부르는 유일한 곳이다(`:430`). 그래서 `dayRanges()`에 넣어 둔
G4 계측은 지금 이 죽은 경로를 통해서만 실행된다. 삭제하려면 G4를 다른 살아 있는 경로로 옮기거나,
`dayRanges()`를 진단용으로만 남기고 `dayDrift()` 쪽으로 계측을 옮겨야 한다. **삭제는 보류한다.** (2026-12-04 확인: 둘 다 아직 `TaptionPlan/Core/SensorDataServices.swift`에 있고, `dayRanges`·`dayDrift`는 `Packages/TaptionPlanStore`로 옮겨졌다. 위 줄 번호는 2026-10-24 기준.)


---

## 3. 설계

### 원칙

1. **정본은 좁게, 파생은 넓게.** 저장은 사실만, 넓은 표현은 파생 계층에서 만든다.
2. **조용한 손실 금지.** 버린 행·강등된 열·무시한 충돌은 전부 센다.
3. **한 번에 한 단계.** 스키마 무변경 → 코덱 → 표 분리 순으로, 각 단계가 독립적으로 되돌릴 수 있게.
4. **측정 없이 최적화하지 않는다.** 위 표에 없는 개선은 하지 않는다.

### 목표 구조

```
L0 raw_events      불변 수신 원본 (kind, id, ts, payload)          — 그대로 유지
L1 readings_hot    하루 조회·지도·재생이 쓰는 좁은 열 (약 12개)     — 신규
   readings_body   나머지 44열을 압축 BLOB 한 칸에                  — 신규
L2 projection      메모리 캐시, 언제든 폐기·재계산                   — 그대로
L3 sealed_days     확정 요약(LZFSE)                                 — 그대로
   backup          월 파일, 스트리밍·청크 암호화                     — 그대로
```

`readings_hot`은 **색인이 아니라 표 분리**로 만든다. 커버링 색인은 +76.5MB(30.6%)를 쓰고 하루 0.15ms를 아끼는 데 그쳤지만, 표를 나누면 그 열들이 원래 행에서 빠져 본문 자체가 줄어든다.

### 코덱 3단계 (0·1단계는 지금 상태, 2단계가 P3)

| 단계 | 방식 | 예상 | 위험 |
| --- | --- | ---: | --- |
| 0 | 현행 (encode → parse → 56열 → data → decode) | 35.9µs | — |
| 1 | `JSONSerialization` 두 통과 제거. `Codable` 합성 대신 `SensorReading`에 열 순서대로 읽고 쓰는 이니셜라이저를 두고, `extra`는 남은 키만 담는다 | ~24.7µs (−31%) | 중간. 왕복 동등성 테스트로 증명 가능 |
| 2 | 이진 컬럼 코덱. 고정 폭 열은 리틀엔디언으로, 가변 열은 길이+바이트. 첫 바이트에 포맷 버전 | 2~4µs (−90%) | 큼. 포맷 버전·폴백·백업 호환 입증 필요 |

1단계는 **스키마를 바꾸지 않는다.** 저장되는 바이트(열 값)가 같으므로 기존 파일·백업과 호환되고, 실패하면 그 함수만 되돌리면 된다. 그래서 1단계를 먼저 한다.

### 품질 게이트 4개

| 게이트 | 재는 것 | 드러나는 곳 | 임계 |
| --- | --- | --- | --- |
| G1 열 강등 | `extra`로 떨어진 열 이름·행 수 | 진단 로그 `store_column_demoted` | 1건이라도 나오면 경보 |
| G2 해독 실패 | 실패 행 수·사유 | `store_row_unreadable` + `sensor_store_unreadable_rows`의 `count` | >0 |
| G4 `day` 불일치 | 저장된 `day`와 현재 달력 기준 `day`가 다른 날·행 수 | `store_day_drift` | >0이면 재계산 안내 |

G3(쓰기 충돌)는 게이트를 만들지 않았다 — 살아 있는 두 경로가 이미 던지거나 세기 때문이다(살아 있는 수집·백업 합치기 경로가 이미 `readingConflict`·`readingConflicts`로 드러냄). 대신 조용히 버리던 `insertNewReadings`를 삭제했다.
G1·G2·G4는 모두 **스키마 무변경**이다. 세는 일만 더한다.

### 백업

지금 구조를 유지한다. 다만 L1/L2 분리 후에는 백업이 두 표를 합쳐 예전과 같은 JSON Lines를 만들어야 하므로, **백업 포맷은 바꾸지 않고 읽기 경로만 바뀐다.** 이게 P2의 유일한 호환성 조건이다.

---

## 4. 남은 단계

### P2-옛안 — 핫/콜드 분리 (보류)

- 다시 꺼낼 조건: 열당 비용을 없앤 지금도 하루 조회가 예산을 넘을 때. 그때는 「하루 투영이 실제로 읽는 열」 목록을 먼저 만든다(융합 엔진은 `motion`·`speed`·`behavior`·`deviceMotion` 등 많은 열을 쓴다).
- `readings_hot` + `readings_body` 도입, `user_version` 3, 기존 파일은 1회 변환.
- 검증: ① 변환 전후 행 수·열 값 동일 ② 백업 파일이 이전과 같은 JSON Lines를 만드는지(바이트 비교) ③ 변환 중단 후 재개 ④ 하루 조회 시간 before/after.
- 기대: 하루 조회 5.52ms → 1.5ms 수준, 본문 크기 감소.

### P3 — 이진 코덱

P2 이후. 포맷 버전·폴백·백업 디코더(`scripts/taption-backup-decode.py`) 동시 갱신 필요.

---

## 5. 하지 않을 것 (측정 근거)

| 후보 | 왜 안 하는가 |
| --- | --- |
| `readings(day, ts)` 색인 | 5.08×지만 그 질의(`day_ranges`)를 부르는 곳이 없다. 이득 0, 비용 +16.2MB |
| 핫 열 커버링 색인 | +76.5MB(30.6%)로 하루 0.15ms 절약. 파일 크기가 더 비싸다 |
| 전체 스캔 질의 튜닝 | `all_readings`는 호출부가 없다 |
| `PRAGMA` 조정 | `synchronous=NORMAL`·WAL·`secure_delete=ON` 모두 이미 켜져 있고, 적재 93,684행/초면 충분하다 |
| 백업 검증 재읽기 제거 | 무결성 확인이 목적이다. 속도와 맞바꾸지 않는다 |

| 열 위치 사전 조회 제거 | 0.8ms(2.7%) 추정. 더 줄이려면 56개 속성의 `init(from:)`을 손으로 써야 해 모델이 바뀔 때 조용히 틀릴 위험이 크다 |

---

## 6. 재현

```bash
# 질의·스키마·색인 비용 (1분 간격 1년)
python3 scripts/pipeline-bench.py --rows 525600 --out build/validation/DPL1024A01

# 코덱 단계 분해 (대리 측정). 20,000회가 기준값이고, 횟수를 줄이면 예열이 덜 돼 더 높게 나온다.
swift scripts/codec-proxy-bench.swift 20000

# 산출물
build/validation/DPL1024A01/pipeline-bench.md
build/validation/DPL1024A01/pipeline-bench.json
```

읽기 경로 분해는 `TaptionStoreColumnCodingTests/testReadPathBreakdown`이 측정해서 출력한다.
`-test-iterations`를 주면 표본이 늘어난다.

```bash
xcodebuild test -project TaptionPlan.xcodeproj -scheme TaptionPlan \
  -destination 'platform=iOS Simulator,id=<기기>' \
  -derivedDataPath build/validation/DPL1024A01/TestDD -parallel-testing-enabled NO \
  -only-testing:TaptionPlanTests/TaptionStoreColumnCodingTests -test-iterations 3
```

**최적화 빌드로 재려면 위 명령에 두 줄을 더한다**. `-configuration Release`는 쓰지 않는다 —
이 저장소에서는 모듈 불일치(`Unable to resolve Swift module dependency…`)나 에셋 카탈로그 오류
(`Failed to write to CAR`)로 실패한다. Debug 구성에 `-O`를 주면 그 문제를 피하면서 `-Onone`↔`-O` 차이만 본다.

```bash
  SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule
```

`--rows`를 바꾸면 규모별 곡선을 볼 수 있다. 스크립트는 저장소 밖 임시 파일만 만들고 `build/validation/`에 결과를 남긴다.

---

## 7. 2026-10-27 실기기 측정이 정정한 것 — 시작 시간의 병목은 `records` 표였다

이 문서의 측정 대상은 `readings`(센서 60열)였다. 그런데 실기기 시작 로그에서 시간을 잡아먹은 것은 같은 파일의 **`records` 표**였다.

| 항목 | 빌드 240 (수정 전) | 빌드 243 (수정 후) |
| --- | --- | --- |
| `repository_local_load` rows | 1,284,890 | **26,702** |
| 그중 `healthkit-sample` | 1,258,394 (**97.9%**) | 0 |
| read / decode | 9,369ms / 69ms | **634.5ms / 78.6ms** |
| `bootstrapped` | 9,944ms | **830ms** |

- `TaptionStoreRepository.load()`가 `allRecordRows()`로 `records` 전체를 읽고, 그중 97.9%를 "스냅샷 해독 목록 13종에 없다"는 이유로 버리고 있었다. 해독은 69ms인데 읽기가 9.4초 — 시간은 전부 SQL 읽기였다.
- `kind IN (…)`로 거르자(`records_kind_start` 색인) 26,702행 / 0.35~0.65초가 됐다. 스냅샷에 종류를 더할 때는 `TaptionStoreRepository.Kind`에도 넣어야 한다 — 빠뜨리면 그 행이 조용히 적재에서 사라진다.
- **교훈**: 시뮬레이터 벤치가 이 병목을 못 잡은 이유는 표본 DB에 `healthkit-sample`이 없었기 때문이다. 코덱·질의를 아무리 재도 **읽는 행 수가 실제와 다르면** 시작 시간은 보이지 않는다. 시작 시간을 판정할 때는 코덱 벤치가 아니라 실기기 `repository_local_load`의 `rows`·`read_ms`를 먼저 본다.
- 이 문서의 P1·P2 결론(행 하나를 싸게 만드는 일)은 그대로 유효하다. 다만 그것은 하루 조회·쓰기 경로의 이야기이고, **시작 시간의 지배 항은 읽는 행 수**였다.
