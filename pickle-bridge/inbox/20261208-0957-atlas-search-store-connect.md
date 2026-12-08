---
id: 20261208-0957-atlas-search-store-connect
created_at: 2026-12-08T09:57:00+09:00
status: blocked
title: Atlas 검색 저장소 연결 — 서버 의미 검색 503 닫힘 풀기(자격 증명만 대표 제공)
from: 비야
request_id: ATS1208A01
basis: 대표 직접 지시(2026-12-08 출근길 통화 "그것도 브릿지에 올려 놔")
---

## 배경

2026-11-24 10:05 대표 결정으로 Bokki Plan의 **서버 의미 검색 저장소는 MongoDB Atlas 무료 M0 하나**로 정했다(`search-store.js` 헤더 주석). 어댑터(index·upsert·delete·query)와 `/search/index`·`/search/query` 라우트는 이미 커밋돼 있지만, **Atlas 접속이 아직 묶이지 않아 `openSearchStore`가 늘 null**이고, 그래서 Pro·베타에게도 `503 search_unavailable`로 닫혀 있다. 기능은 있는데 문이 잠겨 있고, 유료 사용자에게 약속한 "서버 의미 검색"이 지금은 아무도 못 쓰는 상태다.

임베딩·리랭크는 이미 돈다 — `voyage.js`가 `https://ai.mongodb.com/v1`의 `voyage-4-lite`·`rerank-3-lite`를 호출한다. 다만 그건 Atlas 클러스터가 아니라 MongoDB가 운영하는 추론 엔드포인트다. **클러스터 쪽(벡터 저장·조회)이 비어 있는 것이 이번 일이다.**

## 할 일

1. **Atlas 쪽 준비(코드 밖, 대표 또는 비야가 콘솔에서 1회)**
   - 무료 M0 클러스터 확인(리전·조직 `BOKKIYAW`), 데이터베이스 사용자 1개 생성(읽기·쓰기 권한을 그 DB로 한정).
   - `search-store.js` 주석의 이름 그대로 만든다:
     - `ATLAS_DB` 이름, `ATLAS_COLLECTION` 이름
     - **Atlas Search 벡터 인덱스**: path `vector`, numDimensions **1024**, similarity **cosine**, filter 필드 `owner_hash`. 인덱스 이름은 `ATLAS_VECTOR_INDEX`로 넣는다.
   - 네트워크 접근: Cloudflare Worker는 고정 IP가 없으므로 `0.0.0.0/0`을 열어야 한다. 그 전에 **DB 사용자 비밀번호를 강하게** 만들고, 그 사용자는 그 DB만 만질 수 있게 최소 권한으로 둔다(문서에 이유를 적어 남긴다).
2. **서버 배선(코드)**
   - `wrangler.toml`에 `ATLAS_DB`·`ATLAS_COLLECTION`·`ATLAS_VECTOR_INDEX` 변수 자리만 만들고, **`ATLAS_URI`는 넣지 않는다** — 비밀값은 대표가 `npx wrangler secret put ATLAS_URI`로 넣는다(AGENTS 8절).
   - `openSearchStore`가 `ATLAS_URI`가 있을 때만 드라이버를 열고, 없으면 지금처럼 null→503을 유지한다(열어 두는 쪽으로 실패하지 않는다는 원칙 그대로).
   - Atlas 드라이버를 Worker 런타임에서 쓸 수 있는 경로로 붙인다. `mongodb` Node 드라이버가 Workers에서 안 되면 Atlas Data API/HTTPS 경로로 같은 네 어터 동작을 구현하되, **라우트 코드는 바꾸지 않는다**(어댑터 경계 유지). 어느 쪽으로 했는지와 이유를 문서에 적는다.
   - 검색어 원문·백터·장소 이름은 저장하지 않는다는 기존 원칙(벡터+`owner_hash`·`doc_id`·`kind`·`day`·`updated_at`만)을 그대로 지킨다.
3. **스위치·권한 확인**: 서버 의미 검색은 유료·베타 전용이고 기기 스위치(기본 OFF)를 켠 기기만 쓴다(`ai-core.hasProAccess` 판정). 무료 사용자 403 `pro_required`를 유지한다.
4. **무료 한도 문서화**: M0 512MB에서 백터 1024차원 1건이 차지하는 크기, 사용자 1명 하루 기록이 몇 건인지 계산해 **몇 명 규모까지 M0로 버티는지** 적는다(추정임을 명시). 넘으면 유료 클러스터로 옮기는 기준(=이번 일 범위 밖)도 한 줄로 적는다.
5. **비용 경계를 코드·문서에 박는다(돈이 언제 나가는지)** — 아래를 `search-store.js` 주석과 `docs/` 한 곳에 그대로 적고, 코드도 그 선을 넘지 않게 한다:
   - 지금 과금 구조: Atlas 무료 M0는 **0원**이라 `$500` 크레딧이 줄지 않는다. 크레딧(`$500`, 약 2027-11-20까지)과 Voyage 무료 **200M 토큰**은 **유료 사용·클러스터 업그레이드를 덮을 때만** 소진된다. 그 크레딧이 다 닳으면 그 뒤 사용분은 등록된 카드로 넘어간다.
   - 규칙: ① M0 밖으로 올리는 변경(테더·클러스터 등급)은 **대표 결정 없이는 금지**. 지시서를 읽는 세션이 스스로 올리지 않는다. ② 저장소·백터 상한을 코드로 건다 — 사용자당 문서 수·전체 문서 수 상한을 넘으면 새 색인을 거절하고 앱에 “저장 공간이 찾다”고 돌려준다(조용한 유료 전환 금지). ③ 방향은 하나: 넘으면 옮기는 것이 아니라 **멈추는 것**이다. ④ 가능하다면 Atlas 사용량·Voyage 토큰 잔량을 서버가 읽지 말고, 대표가 볼 수 있는 모니터링 한 곳(BOKKI AI 대시보드)에 손으로 적는 항목으로 남긴다(비밀값 추가 없이).
   - “크레딧 다 썼다”는 판단을 코드가 추정해 말하지 않는다. 잔량은 콘솔 실측이고, 못 읽으면 `미확인`으로 적는다.
6. **야간 진단**: `ATLAS_URI`가 들어간 뒤에도 `/search/query`가 503이면 로그에 `search_unavailable`만 남기지 않게, 원인을 네 가지(“URI 미설정 / 연결 실패 / 인덳스 없음 / 권한 거부”)로 나눠 남긴다 — 단, 접속 문자열·호스트명은 로그·응답에 쓰지 않는다.

## 확인 기준
- `ATLAS_URI`가 있을 때 `/search/index`(upsert)·`/search/query`(topK)가 스테이징에서 200으로 돈다. 같은 `docId`를 두 번 upsert하면 1건으로 유지된다.
- `DELETE /search/index`가 그 소유자 문서만 지운다(다른 소유자 문서는 남는다) — 시험으로 증명.
- `ATLAS_URI`가 없을 때 동작이 지금과 같다(503, 다른 경로로 새지 않음).
- 저장된 문서에 원문·제목·장소 이름·좌표가 없음을 실제 조회 결과로 보여 준다.
- 기존 서버 시험 전부 통과.

## 하지 말 것
- **서버 배포 금지.** 비밀값 주입과 배포는 대표가 터미널에서 한다. 구현·시험·커밋까지만.
- `ATLAS_URI`·비밀번호·접속 문자열을 코드·문서·커밋·로그에 쓰지 않는다.
- Atlas 유료 클러스터로 임의 업그레이드 금지(고정비 0원 원칙). `$500` 크레딧이 있어도 M0을 기본으로 둔다.
- Cloudflare Vectorize로 동시에 가지 않는다(저장소가 둘로 갈리면 "끄기 = 삭제"가 어긋난다 — 기존 결정 유지).
- 원문을 서버에 저장하는 쪽으로 설계를 바꾸지 않는다.

## 참고
- `server/trip-relay/src/search-store.js` 헤더 주석이 요구 이름을 그대로 적고 있다.
- `server/trip-relay/src/voyage.js`(임베딩·리랭크), `ai-core.js`(`hasProAccess`, `serverSearchDenied`), `api-limits.js`(여행 호출 상한).
- 대표가 줄 것: `ATLAS_URI` 1개(+ Atlas 콘솔에서 DB 사용자·벡터 인덱스가 만들어졌는지 확인). 그 전까지 코드는 `ATLAS_URI` 없는 상태로도 안전하게 돌아야 한다.

## 클로드 코드 회신

- 처리: 일부 (연결 코드·단위 시험 끝, Atlas 준비·비밀값·실제 접속 확인이 남음)
- 요청 ID: ATS1208A01
- 시작·끝: 2026-12-08 10:10 ~ 10:59 KST
- 커밋: `b445585`
- 세션: 클라우드 세션(메인 개발 세션 아님). 브랜치 `claude/project-thread-3aihcl`, main 병합은 메인 세션 몫. 대표 지시 2026-12-08 「처리해」.
- 바꾼 파일: `server/trip-relay/src/search-store.js`, `src/account.js`, `src/api-usage.js`, `wrangler.toml`, `package.json`·`package-lock.json`, `README.md`, `test/atlas-store.test.mjs`(새 파일), `test.md`
- 한 일: `ATLAS_URI`가 있을 때만 공식 `mongodb` 드라이버(7.10.0)로 요청마다 연결을 열고 닫는다(Atlas Data API는 종료돼 못 씀). URI가 없으면 지금과 똑같이 `503 search_unavailable`. 문서 수 상한(전체 20,000·사용자당 3,000)을 넘으면 새 색인을 거절하고 `507 search_storage_full`(유료로 넘어가지 않고 멈춤). 503 원인을 `connect_failed`·`auth_denied`·`index_missing`으로 나눠 응답·로그에 남긴다(접속 문자열·호스트 이름 없음). M0 용량 어림과 비용 경계는 `search-store.js` 머리말과 README 「서버 의미 검색 저장소 연결」.
- 검증: 클라우드 node 22에서 `npm test` 576건 통과·실패 0(새 시험 6건, 가짜 드라이버). `wrangler deploy --dry-run` 묶음 성공(gzip 약 463KB). 로컬 Workers 런타임에서 드라이버가 읽히고 닿지 않는 주소가 `connect_failed`로 분류되는 것 확인.
- 확인 안 함: 진짜 Atlas 접속 — 색인·조회 200, 같은 문서 두 번 upsert 1건, 소유자 문서만 삭제, 저장 문서에 원문 없음(실제 조회), 요청당 연결 시간.
- 남은 것(대표 몫): ① Atlas 콘솔 준비(README에 순서: DB 사용자 1명, 컬렉션, 벡터 인덱스, 네트워크 접근) ② `ATLAS_URI` 비밀값 넣기 ③ 스테이징에서 위 확인 ④ 배포 지시. 운영 대시보드의 크레딧·용량 잔량은 손으로 적는 항목으로 남김.
- 물음: Worker는 고정 IP가 없어 Atlas 네트워크 접근을 `0.0.0.0/0`으로 열어야 합니다. 괜찮은지 정해 주세요. (추천) 연다. 대신 DB 사용자 권한을 그 DB 읽기·쓰기로만 좁히고 긴 무작위 비밀번호를 쓴다.
