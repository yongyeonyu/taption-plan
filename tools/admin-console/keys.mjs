// KEY1121A01: 앱(BOKKI Plan)·중계 서버(server/trip-relay)가 쓰는 외부 API 키를 이 맥에서만 모아 둔다.
//
// - 값은 `tools/admin-console/secrets.local.json`(git 제외, 파일 600)에만 쓴다. 시험은 ADMIN_CONSOLE_KEYS로 임시 파일을 쓴다.
// - 화면·API 응답·기록에는 원문을 다시 내보내지 않는다(끝 4자리 마스킹만). 원문을 꺼내는 길은 터미널의 `--print-key` 하나뿐이다.
// - Cloudflare 시크릿 반영(`wrangler secret put`)·앱 빌드 설정 반영은 하지 않고 명령만 안내한다(배포는 대표 승인 사안).
// - 사용량은 공급자가 알려 주는 길이 없으면 「확인 불가」와 이유를 쓴다. 한도는 코드·설정에 적힌 값만 쓴다(추측값 없음).
import { chmodSync, existsSync, mkdirSync, readFileSync, renameSync, statSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
// API1124A01: 한도 숫자는 서버의 한도 표 하나에서 읽는다(같은 저장소, 의존 패키지 없음). 여기에 숫자를 다시 적지 않는다.
import { VOYAGE_CAPS, counterDefault, voyageTier1Text } from "../../server/trip-relay/src/api-limits.js";

const HERE = dirname(fileURLToPath(import.meta.url));

/** 작업용 사본(git worktree)이면 원래 저장소 폴더(server.mjs의 mainCheckout과 같은 규칙). 키 파일은 사본마다 따로 두지 않는다. */
function mainRepo(repo = resolve(HERE, "../..")) {
  try {
    const gitdir = /^gitdir:\s*(.+)$/m.exec(readFileSync(join(repo, ".git"), "utf8"))?.[1]?.trim();
    const marker = gitdir ? gitdir.lastIndexOf(`${sep}.git${sep}worktrees${sep}`) : -1;
    return marker > 0 ? gitdir.slice(0, marker) : repo;
  } catch { return repo; }
}

// 대표 지시(2026-11-21): 키 원문·만료일은 일반 설정(config.local.json)과 나눠 `tools/admin-console/secrets.local.json`(git 제외, 600)에 둔다.
export const KEYS_FILE = process.env.ADMIN_CONSOLE_KEYS ?? join(mainRepo(), "tools/admin-console/secrets.local.json");
/** 처음(KEY1121A01 첫 판)에 쓰던 저장소 밖 파일. 있으면 한 번 옮겨 온다. */
export const LEGACY_KEYS_FILE = process.env.ADMIN_CONSOLE_KEYS_LEGACY ?? join(homedir(), ".bokki-admin-console", "keys.json");

const perDay = (counter) => counterDefault(counter).toLocaleString("en-US");
/** 오늘 쓴 수를 읽는 길: 서버 `GET /admin/api-usage`(「API 사용량」 탭과 같은 값). 서버가 답하지 않으면 지금처럼 확인 불가로 보인다. */
const TODAY_FROM_SERVER = "서버가 센 수를 「API 사용량」 탭과 같은 길(/admin/api-usage)로 읽습니다. 서버가 답하지 않으면 확인 불가";
const DATA_GO_KR = "공공데이터포털(data.go.kr) › 마이페이지 › 데이터활용 › 활용신청 현황에서 키별 활용기간·트래픽을 봅니다";

/**
 * 키 목록. where: "server"(Worker 시크릿) | "app"(앱 빌드 설정 `TaptionPlan/AppSecrets.local.xcconfig`).
 * usage.kind: "unavailable"(확인 불가) | "limit"(우리가 정한 한도만 앎). limit 값은 저장소 코드·README에 적힌 것만.
 */
export const KEY_CATALOG = [
  { name: "POSTHOG_PROJECT_ID", kind: "reports", where: "mac", provider: "PostHog", group: "제보·로그", optional: true,
    feature: "Plan 프로젝트 번호(숫자)", missing: "제보와 로그를 조회할 수 없습니다",
    usage: { kind: "none", reason: "프로젝트 식별 번호", where: "PostHog › Project settings" }, expiryHint: "프로젝트 변경 시 교체" },
  { name: "POSTHOG_QUERY_API_KEY", kind: "reports", where: "mac", provider: "PostHog", group: "제보·로그", optional: true,
    feature: "Plan 프로젝트에만 Query Read 권한을 준 조회 키", missing: "제보와 로그를 조회할 수 없습니다",
    usage: { kind: "unavailable", reason: "목록과 상세를 열 때만 조회합니다", where: "PostHog › Service accounts" }, expiryHint: "만료 전에 재발급해 교체" },
  { name: "ICN_API_KEY", kind: "external", where: "server", provider: "인천국제공항공사(공공데이터포털)", group: "항공편",
    feature: "항공편 조회 — 인천공항 정기 스케줄과 당일 운항현황(지연·탑승구)", missing: "인천 항공편 조회가 503(flight_key_missing)이 되고 앱은 「직접 입력 + 편명으로 검색」으로 넘어갑니다",
    usage: { kind: "limit", limit: `서버 전체 하루 ${perDay("flights")}회(FLIGHT_DAILY_CALLS 기본값, KAC와 함께 셈) · 공급자 개발계정 일 500회`, reason: TODAY_FROM_SERVER, where: DATA_GO_KR }, usageRef: { counter: "flights" },
    expiryHint: "공공데이터포털 활용기간(신청 화면에 표시)" },
  { name: "KAC_API_KEY", kind: "external", where: "server", provider: "한국공항공사(공공데이터포털)", group: "항공편",
    feature: "항공편 조회 — 김포·제주 등 전국 공항 국내선·국제선 스케줄(인천 제외)", missing: "인천 밖 공항의 항공편 조회가 503(flight_key_missing)이 되고 앱은 직접 입력으로 넘어갑니다",
    usage: { kind: "limit", limit: `서버 전체 하루 ${perDay("flights")}회(FLIGHT_DAILY_CALLS 기본값, ICN과 함께 셈)`, reason: TODAY_FROM_SERVER, where: DATA_GO_KR }, usageRef: { counter: "flights" },
    expiryHint: "공공데이터포털 활용기간(신청 화면에 표시)" },
  { name: "EX_API_KEY", kind: "external", where: "server", provider: "한국도로공사(data.ex.co.kr)", group: "길·교통",
    feature: "고속도로 요금 — 영업소 위치·영업소간 통행료(차종별)", missing: "/ex/units·/ex/fare가 503(ex_key_missing)이 되고 앱은 같은 길의 지난 통행료만 씁니다",
    usage: { kind: "unavailable", reason: "공급자 한도는 코드에 적힌 값이 없음. 서버가 상류 호출 수만 셈(global:ex, 캐시: 영업소 7일·요금 1일)", where: "data.ex.co.kr › OpenAPI 활용 › 인증키 화면" }, usageRef: { counter: "ex" },
    expiryHint: "data.ex.co.kr 인증키 화면(공공데이터포털 키와 다름)" },
  { name: "TAGO_SERVICE_KEY", kind: "external", where: "server", provider: "국토교통부 TAGO(공공데이터포털)", group: "길·교통",
    feature: "버스 정류장·노선 조회(/tago/stops·/tago/routes). TOUR_API_KEY가 없으면 관광공사 사진에도 대신 쓰입니다", missing: "버스 정류장·노선 조회가 503이 되어 꺼지고, TOUR_API_KEY도 없으면 관광공사 사진도 꺼집니다",
    usage: { kind: "unavailable", reason: "공급자 한도는 코드에 적힌 값이 없음. 서버는 카카오와 같은 검색 한도(키마다 하루 500)로 막고 상류 호출 수만 셈(global:tago)", where: DATA_GO_KR }, usageRef: { counter: "tago" },
    expiryHint: "공공데이터포털 활용기간(「일반 인증키 Decoding」 값)" },
  { name: "KAKAO_REST_API_KEY", kind: "external", where: "server", provider: "카카오 디벨로퍼스", group: "길·교통",
    feature: "장소 검색(카카오 로컬 키워드)·길찾기 중계·고속도로 영업소 좌표 보정", missing: "/kakao/keyword가 503이 되고 앱은 Apple 검색만 씁니다(길찾기 중계도 꺼짐)",
    usage: { kind: "limit", limit: `검색 키(설치)마다 하루 500회, IP당 1분 60회(서버 한도) · 서버 전체 하루 ${perDay("kakao")}회(KAKAO_DAILY 기본값)`, reason: TODAY_FROM_SERVER, where: "카카오 디벨로퍼스 › 내 애플리케이션 › 해당 앱 화면" }, usageRef: { counter: "kakao" },
    expiryHint: "REST 키는 재발급 전까지 쓰는 방식 — 갱신일을 직접 적어 두세요" },
  { name: "GOOGLE_PLACES_KEY", kind: "external", where: "server", provider: "Google Cloud(Places API New)", group: "사진",
    feature: "장소 사진 — 구글 장소의 첫 사진(장소 하나에 호출 두 번)", missing: "사진 출처 google이 503이 되고 앱은 다음 출처로 넘어갑니다",
    usage: { kind: "limit", limit: `하루 ${perDay("google-places")}건(대표가 구글 콘솔에서 건 상한, 코드 주석 GPH1114A11 · 서버도 호출마다 셈)`, reason: TODAY_FROM_SERVER, where: "Google Cloud 콘솔 › API 및 서비스 › Places API › 할당량·측정항목" }, usageRef: { counter: "google-places" },
    expiryHint: "API 키 자체는 만료가 없고 결제 계정 상태를 확인" },
  { name: "MAPILLARY_TOKEN", kind: "external", where: "server", provider: "Mapillary", group: "사진",
    feature: "장소 사진 — 좌표 둘레 약 60m 거리 사진", missing: "사진 출처 mapillary가 503이 되어 꺼집니다",
    usage: { kind: "unavailable", reason: "공급자 사용량 API를 쓰지 않고 서버도 세지 않음", where: "Mapillary 개발자 화면(앱 토큰)" }, expiryHint: "공급자 화면에서 확인" },
  { name: "TOUR_API_KEY", kind: "external", where: "server", provider: "한국관광공사 TourAPI(공공데이터포털)", group: "사진",
    feature: "장소 사진 — 관광공사 관광지 대표 사진(이름 검색, 좌표 3km 안)", missing: "TAGO_SERVICE_KEY로 대신 부르고, 둘 다 없으면 사진 출처 tour가 꺼집니다",
    usage: { kind: "unavailable", reason: "공급자 한도는 활용신청 화면에서 확인 필요. 서버가 상류 호출 수를 셈(global:tour)", where: DATA_GO_KR }, usageRef: { counter: "tour" }, expiryHint: "공공데이터포털 활용기간" },
  { name: "UNSPLASH_ACCESS_KEY", kind: "external", where: "server", provider: "Unsplash", group: "사진",
    feature: "장소 사진 — 이름으로 찾은 풍경 사진(3장)", missing: "사진 출처 unsplash가 503이 되어 꺼집니다",
    usage: { kind: "unavailable", reason: "서버가 세지 않음(공급자는 응답 머리글로 시간당 남은 수를 알려 주지만 서버가 저장하지 않음)", where: "unsplash.com/oauth/applications › 해당 앱" }, expiryHint: "공급자 화면에서 확인" },
  { name: "PEXELS_API_KEY", kind: "external", where: "server", provider: "Pexels", group: "사진",
    feature: "장소 사진 — 이름으로 찾은 풍경 사진(3장)", missing: "사진 출처 pexels가 503이 되어 꺼집니다",
    usage: { kind: "unavailable", reason: "서버가 세지 않음", where: "pexels.com/api › 내 API 키 화면" }, expiryHint: "공급자 화면에서 확인" },
  { name: "APNS_KEY_P8", kind: "internal", where: "server", provider: "Apple Developer(APNs 인증 키)", group: "푸시 알림", multiline: true,
    feature: "푸시 알림 — .p8 파일 내용 전체(-----BEGIN PRIVATE KEY----- 포함)", missing: "APNS_KEY_ID·APNS_TEAM_ID와 셋 중 하나라도 없으면 서버가 푸시를 하나도 보내지 않습니다",
    usage: { kind: "unavailable", reason: "서버가 보낸 수를 내보내지 않음", where: "Apple Developer › Certificates, Identifiers & Profiles › Keys" }, expiryHint: "Apple Developer › Keys에서 폐기 여부 확인" },
  { name: "APNS_KEY_ID", kind: "internal", where: "server", provider: "Apple Developer", group: "푸시 알림",
    feature: "푸시 알림 — APNs 인증 키 ID", missing: "푸시를 보내지 않습니다", usage: { kind: "none", reason: "사용량 개념 없음(식별자)", where: "Apple Developer › Keys" }, expiryHint: "APNS_KEY_P8과 같음" },
  { name: "APNS_TEAM_ID", kind: "internal", where: "server", provider: "Apple Developer", group: "푸시 알림",
    feature: "푸시 알림 — 개발자 팀 ID", missing: "푸시를 보내지 않습니다", usage: { kind: "none", reason: "사용량 개념 없음(식별자)", where: "Apple Developer › Membership" }, expiryHint: "Apple 개발자 멤버십 갱신일" },
  { name: "KAKAO_NATIVE_APP_KEY", kind: "app", where: "app", provider: "카카오 디벨로퍼스", group: "iOS 앱",
    feature: "카카오 지도(지도 종류 선택) — 앱에 들어가는 네이티브 앱 키", missing: "앱 설정에서 「카카오 지도」를 고를 수 없습니다",
    usage: { kind: "unavailable", reason: "기기에서 바로 부르므로 서버가 셀 수 없음", where: "카카오 디벨로퍼스 › 내 애플리케이션 › 해당 앱 화면" }, expiryHint: "재발급 전까지 쓰는 방식" },
  { name: "POSTHOG_API_KEY", kind: "app", where: "app", provider: "PostHog", group: "iOS 앱",
    feature: "진단 업로드 — 설정의 진단 보내기(PHG1120A01) 프로젝트 키", missing: "앱의 진단 업로드 버튼이 꺼집니다",
    usage: { kind: "unavailable", reason: "기기에서 바로 올리므로 서버가 셀 수 없음", where: "PostHog › Settings › Billing·Usage" }, expiryHint: "프로젝트 키는 만료가 없고 프로젝트 삭제·재발급 때 바뀜" },
  { name: "APNS_TOPIC", kind: "internal", where: "server", provider: "Apple Developer", group: "푸시 알림", optional: true,
    feature: "푸시 알림 — 번들 ID가 com.taption.plan이 아닐 때만 넣는 토픽", missing: "기본값 com.taption.plan을 씁니다(대부분 비워 둠)",
    usage: { kind: "none", reason: "사용량 개념 없음(설정값)", where: "Apple Developer › Identifiers" }, expiryHint: "만료 없음(설정값)" },
  { name: "PIN_PEPPER", kind: "internal", where: "server", provider: "우리가 만든 무작위 값", group: "서버 내부", danger: "바꾸거나 잃으면 모든 사용자의 PIN이 맞지 않게 되어 앱에서 PIN을 다시 정해야 합니다. 서버에 이미 있으면 교체하지 마세요.",
    feature: "PIN 확인 — 서버가 PIN 검증값을 만들 때 섞는 비밀(32바이트 이상 무작위)", missing: "PIN 확인이 모두 503(pin_check_unavailable)이 되어 키 연결·OAuth 연결이 막힙니다",
    usage: { kind: "none", reason: "사용량 개념 없음(내부 비밀)", where: "없음(우리 서버 안에서만 씀)" }, expiryHint: "만료 없음 — 바꾸지 않는 값" },
  { name: "CLASSIFIER_ADMIN_TOKEN", kind: "internal", where: "server", provider: "우리가 만든 무작위 값", group: "서버 내부",
    feature: "분류 표본 관리 길(/classifier-samples/admin) 읽기용 토큰(32자 이상)", missing: "관리 길이 503이 됩니다(앱 기능에는 영향 없음)",
    usage: { kind: "none", reason: "사용량 개념 없음(관리 토큰)", where: "없음" }, expiryHint: "만료 없음 — 새어 나갔다고 의심되면 교체" },
  { name: "AI_LEARNING_KEY", kind: "internal", where: "server", provider: "우리가 만든 무작위 값", group: "서버 내부",
    feature: "복희 AI 비식별 학습 봉인 키(32자 이상, AIG1122A01 Step 5). 서버 시크릿과 이 맥에 같은 값을 둬야 야간 학습이 풉니다", missing: "학습 기록을 남기지 않습니다(평문 저장 없음). 야간 학습이 할 일이 없습니다",
    usage: { kind: "none", reason: "사용량 개념 없음(내부 비밀)", where: "없음" }, expiryHint: "만료 없음 — 바꾸면 그 전 학습 기록은 풀 수 없음" },
  { name: "SHARED_RULES_ADMIN_TOKEN", kind: "internal", where: "server", provider: "우리가 만든 무작위 값", group: "서버 내부",
    feature: "공통 규칙 묶음 올리기 관리 길(/shared/admin/) 토큰(32자 이상, ~/.bokki-shared-rules/admin.json에도 둠)", missing: "공통 규칙 관리 길이 503이 됩니다",
    usage: { kind: "none", reason: "사용량 개념 없음(관리 토큰)", where: "없음" }, expiryHint: "만료 없음 — 새어 나갔다고 의심되면 교체" },
  { name: "SHARED_RULES_PUBLIC_KEY", kind: "internal", where: "server", provider: "우리가 만든 Ed25519 키 쌍", group: "서버 내부", alsoApp: true,
    feature: "공통 규칙 묶음 서명 확인용 공개 키(base64, 비밀 아님). 앱 xcconfig에도 같은 값", missing: "서버 관리 길이 503이 되고 받기는 version 0만, 앱은 공통 규칙을 받지 않습니다",
    usage: { kind: "none", reason: "사용량 개념 없음(공개 키)", where: "없음" }, expiryHint: "만료 없음 — 서명 키를 바꿀 때 함께 교체" },
  { name: "ALGOLIA_APP_ID", kind: "ai", where: "server", provider: "Algolia", group: "도시 팩 검색(Algolia)",
    feature: "도시 팩 검색 색인(SRCH1121A01) — Algolia 앱 ID(비밀 아님, 세 키가 함께 있어야 동작)", missing: "도시 팩 검색이 503(algolia_not_configured)이 되고 앱은 기기 로컬 검색으로 폴백합니다",
    usage: { kind: "none", reason: "사용량 개념 없음(식별자)", where: "Algolia 대시보드 › Settings › API Keys" }, expiryHint: "만료 없음(식별자)" },
  { name: "ALGOLIA_WRITE_KEY", kind: "ai", where: "server", provider: "Algolia", group: "도시 팩 검색(Algolia)",
    feature: "도시 팩 검색 — 색인 쓰기 키(팩 올린 뒤 배치 색인·옛 버전 삭제, 서버에만)", missing: "색인 쓰기가 503이 되어 새 팩이 검색에 오르지 않고, 앱은 기기 로컬 검색으로 폴백합니다",
    usage: { kind: "unavailable", reason: "서버가 색인 쓰기 수를 내보내지 않음", where: "Algolia 대시보드 › Usage(레코드·요청 수)" }, expiryHint: "Algolia 키는 만료를 걸지 않았다면 없음 — 대시보드 API Keys에서 확인" },
  { name: "ALGOLIA_SEARCH_KEY", kind: "ai", where: "server", provider: "Algolia", group: "도시 팩 검색(Algolia)",
    feature: "도시 팩 검색 — 검색 전용 키. 서버가 이 키로 도시·버전 필터와 유효 시간을 건 Secured API Key를 만들어 앱에 줍니다", missing: "앱에 줄 Secured Key를 발급하지 못해(503 algolia_key_missing, 쓰기 키로 대신하지 않음) 앱은 기기 로컬 검색으로 폴백합니다",
    usage: { kind: "limit", limit: `검색 프록시 하루 ${perDay("algolia-search")}회(ALGOLIA_SEARCH_DAILY 기본값) · Secured Key 발급 하루 ${perDay("algolia-key")}회(ALGOLIA_KEY_DAILY 기본값)`, reason: TODAY_FROM_SERVER, where: "Algolia 대시보드 › Usage" }, usageRef: { counter: "algolia-search" }, expiryHint: "Algolia 키는 만료를 걸지 않았다면 없음 — 대시보드 API Keys에서 확인" },
  { name: "VOYAGE_API_KEY", kind: "ai", where: "server", provider: "Voyage AI(MongoDB Atlas)", group: "의미 검색(Voyage AI)",
    feature: "의미 검색(VYG1124A01) — 기록·장소·여행의 임베딩·리랭크. 서버(/search/embed·/search/rerank)에서만 씁니다", missing: "의미 검색 길이 503(unavailable)이 되고 앱은 기기 안 검색만 씁니다",
    usage: { kind: "limit", limit: `하루 ${VOYAGE_CAPS.dailyTokens.toLocaleString("en-US")} 토큰(임베딩) · 모델별 누적 임베딩 ${VOYAGE_CAPS.totalTokens.toLocaleString("en-US")} / 리랭크 ${VOYAGE_CAPS.rerankTotalTokens.toLocaleString("en-US")} 토큰(VOYAGE_DAILY_TOKEN_CAP·VOYAGE_TOTAL_TOKEN_CAP·VOYAGE_RERANK_TOTAL_TOKEN_CAP 기본값) · ${voyageTier1Text()} · 서버 기본 ${VOYAGE_CAPS.rpm} RPM / ${VOYAGE_CAPS.tpm.toLocaleString("en-US")} TPM(VOYAGE_RPM·VOYAGE_TPM)`, reason: TODAY_FROM_SERVER, where: "MongoDB Atlas › AI Model APIs › 사용량" },
    usageRef: { api: "voyage" }, expiryHint: "Atlas 콘솔의 API 키 화면에서 확인 — 무료 토큰은 다시 차지 않음" },
  { name: "AWS_ACCESS_KEY_ID", kind: "ai", where: "server", provider: "AWS(IAM)", group: "AI 도우미(AWS Bedrock)",
    feature: "AI 도우미 — Bedrock Converse 호출용 IAM 액세스 키 ID(AI1121A01)", missing: "AWS_SECRET_ACCESS_KEY와 둘 중 하나라도 없으면 Bedrock 호출이 꺼집니다",
    usage: { kind: "unavailable", reason: "서버가 호출 수·토큰 수를 내보내지 않음", where: "AWS 콘솔 › Billing and Cost Management › 비용 탐색기(서비스: Bedrock), Bedrock › 사용량" }, expiryHint: "IAM 액세스 키는 만료가 없음 — 교체 주기(예: 90일)를 메모" },
  { name: "AWS_SECRET_ACCESS_KEY", kind: "ai", where: "server", provider: "AWS(IAM)", group: "AI 도우미(AWS Bedrock)",
    feature: "AI 도우미 — IAM 비밀 액세스 키(SigV4 서명)", missing: "Bedrock 호출이 꺼집니다",
    usage: { kind: "unavailable", reason: "서버가 호출 수·토큰 수를 내보내지 않음", where: "AWS 콘솔 › Billing and Cost Management › 비용 탐색기" }, expiryHint: "AWS_ACCESS_KEY_ID와 함께 교체" },
  { name: "AWS_SESSION_TOKEN", kind: "ai", where: "server", provider: "AWS(STS)", group: "AI 도우미(AWS Bedrock)", optional: true,
    feature: "AI 도우미 — 임시 자격 증명을 쓸 때만 넣는 세션 토큰(선택)", missing: "영구 IAM 키를 쓰면 비워 둡니다",
    usage: { kind: "none", reason: "사용량 개념 없음(선택 자격 증명)", where: "없음" }, expiryHint: "임시 자격 증명은 몇 시간 안에 만료 — 영구 키 권장" },
  { name: "AWS_REGION", kind: "ai", where: "server", provider: "AWS", group: "AI 도우미(AWS Bedrock)", optional: true,
    feature: "AI 도우미 — Bedrock 지역(비밀 아님)", missing: "기본값 us-east-1을 씁니다",
    usage: { kind: "none", reason: "사용량 개념 없음(설정값)", where: "없음" }, expiryHint: "만료 없음(설정값)" },
  { name: "AWS_BEDROCK_MODEL_ID", kind: "ai", where: "server", provider: "AWS Bedrock", group: "AI 도우미(AWS Bedrock)", optional: true,
    feature: "AI 도우미 — 쓸 모델 ID(비밀 아님, 예: Haiku 추론 프로필 ID)", missing: "기본값 us.amazon.nova-lite-v1:0을 씁니다",
    usage: { kind: "none", reason: "사용량 개념 없음(설정값)", where: "AWS 콘솔 › Bedrock › 모델 액세스" }, expiryHint: "만료 없음(설정값)" },
  { name: "AZURE_OPENAI_ENDPOINT", kind: "ai", where: "server", provider: "Microsoft Azure OpenAI", group: "AI 도우미(Azure 보조)", optional: true,
    feature: "복희 AI /ai/command — Bedrock이 실패할 때 쓰는 보조 공급자의 주소(https://<이름>.openai.azure.com, AIG1122A01)", missing: "Azure 보조 없이 Bedrock만 씁니다",
    usage: { kind: "none", reason: "사용량 개념 없음(설정값)", where: "Azure 포털 › Azure OpenAI › 리소스 › 키 및 엔드포인트" }, expiryHint: "만료 없음(설정값)" },
  { name: "AZURE_OPENAI_API_KEY", kind: "ai", where: "server", provider: "Microsoft Azure OpenAI", group: "AI 도우미(Azure 보조)", optional: true,
    feature: "복희 AI /ai/command — Azure 보조 호출 키", missing: "Azure 보조가 꺼집니다",
    usage: { kind: "unavailable", reason: "서버가 호출 수·토큰 수를 내보내지 않음", where: "Azure 포털 › 비용 관리 › 비용 분석(서비스: Azure OpenAI)" }, expiryHint: "키는 만료가 없음 — 키1/키2를 번갈아 교체" },
  { name: "AZURE_OPENAI_DEPLOYMENT", kind: "ai", where: "server", provider: "Microsoft Azure OpenAI", group: "AI 도우미(Azure 보조)", optional: true,
    feature: "복희 AI /ai/command — Azure 배포 이름(비밀 아님, 경량 모델 권장)", missing: "Azure 보조가 꺼집니다",
    usage: { kind: "none", reason: "사용량 개념 없음(설정값)", where: "Azure AI Foundry › 배포" }, expiryHint: "만료 없음(설정값)" },
  // CRD1128A01 2-3: 맥 공급자 크레딧 실측 동기화 전용 읽기 키(서버·앱에 올리지 않음).
  { name: "AWS_BILLING_ACCESS_KEY_ID", kind: "ai", where: "mac", provider: "AWS Billing(읽기 전용)", group: "크레딧 동기화(이 맥 전용)", optional: true,
    feature: "크레딧 동기화(CRD1128A01 2-3) — AWS Billing/Free Tier 읽기 전용 IAM 키 ID", missing: "AWS 자동 실측 동기화를 건너뛰고 수동 입력만 씁니다",
    usage: { kind: "none", reason: "이 맥 동기화 전용(서버 미사용)", where: "AWS IAM › 사용자 › 보안 자격 증명" }, expiryHint: "교체 주기(예: 90일)를 메모" },
  { name: "AWS_BILLING_SECRET_ACCESS_KEY", kind: "ai", where: "mac", provider: "AWS Billing(읽기 전용)", group: "크레딧 동기화(이 맥 전용)", optional: true,
    feature: "크레딧 동기화 — AWS Billing 읽기 전용 비밀 키", missing: "AWS 자동 실측 동기화를 건너뜁니다",
    usage: { kind: "none", reason: "이 맥 동기화 전용(서버 미사용)", where: "AWS IAM › 사용자 › 보안 자격 증명" }, expiryHint: "AWS_BILLING_ACCESS_KEY_ID와 함께 교체" },
  { name: "ELEVENLABS_API_KEY", kind: "ai", where: "mac", provider: "ElevenLabs", group: "크레딧 동기화(이 맥 전용)", optional: true,
    feature: "크레딧 동기화 — 구독 문자 사용량(/v1/user/subscription) 읽기", missing: "ElevenLabs 자동 실측 동기화를 건너뜁니다",
    usage: { kind: "unavailable", reason: "동기화 실행 때 공급자에서 읽습니다", where: "ElevenLabs › Profile › API Keys" }, expiryHint: "만료 없음(필요 시 재발급)" },
  { name: "DEEPGRAM_API_KEY", kind: "ai", where: "mac", provider: "Deepgram", group: "크레딧 동기화(이 맥 전용)", optional: true,
    feature: "크레딧 동기화 — 프로젝트 잔액(/v1/projects/{id}/balances) 읽기", missing: "Deepgram 자동 실측 동기화를 건너뜁니다",
    usage: { kind: "unavailable", reason: "동기화 실행 때 공급자에서 읽습니다", where: "Deepgram 콘솔 › API Keys" }, expiryHint: "키 생성 시 설정한 만료일 확인" },
  { name: "DEEPGRAM_PROJECT_ID", kind: "ai", where: "mac", provider: "Deepgram", group: "크레딧 동기화(이 맥 전용)", optional: true,
    feature: "크레딧 동기화 — Deepgram 프로젝트 ID(잔액 조회 경로에 사용)", missing: "Deepgram 자동 실측 동기화를 건너뜁니다",
    usage: { kind: "none", reason: "사용량 개념 없음(식별자)", where: "Deepgram 콘솔 › Settings" }, expiryHint: "만료 없음(식별자)" },
  { name: "POSTHOG_BILLING_API_KEY", kind: "ai", where: "mac", provider: "PostHog(billing:read)", group: "크레딧 동기화(이 맥 전용)", optional: true,
    feature: "크레딧 동기화 — PostHog 사용량/청구 읽기 전용 개인 키(billing:read)", missing: "PostHog 자동 실측 동기화를 건너뜁니다",
    usage: { kind: "unavailable", reason: "동기화 실행 때 공급자에서 읽습니다", where: "PostHog › Personal API Keys" }, expiryHint: "만료 없음(재발급 시 교체)" },
  { name: "ATLAS_ORG_ID", kind: "ai", where: "mac", provider: "MongoDB Atlas", group: "크레딧 동기화(이 맥 전용)", optional: true,
    feature: "크레딧 동기화 — Atlas 조직 ID(진행 중 청구서 조회용)", missing: "Atlas 자동 실측 동기화를 건너뜁니다",
    usage: { kind: "none", reason: "사용량 개념 없음(식별자)", where: "MongoDB Atlas › Organization Settings" }, expiryHint: "만료 없음(식별자)" },
  { name: "ATLAS_PUBLIC_KEY", kind: "ai", where: "mac", provider: "MongoDB Atlas", group: "크레딧 동기화(이 맥 전용)", optional: true,
    feature: "크레딧 동기화 — Atlas Org Billing Viewer 공개 키", missing: "Atlas 자동 실측 동기화를 건너뜁니다",
    usage: { kind: "none", reason: "이 맥 동기화 전용", where: "MongoDB Atlas › Access Manager › API Keys" }, expiryHint: "Atlas 키 화면에서 확인" },
  { name: "ATLAS_PRIVATE_KEY", kind: "ai", where: "mac", provider: "MongoDB Atlas", group: "크레딧 동기화(이 맥 전용)", optional: true,
    feature: "크레딧 동기화 — Atlas Org Billing Viewer 비밀 키", missing: "Atlas 자동 실측 동기화를 건너뜁니다",
    usage: { kind: "none", reason: "이 맥 동기화 전용", where: "MongoDB Atlas › Access Manager › API Keys" }, expiryHint: "ATLAS_PUBLIC_KEY와 함께 교체" },
  { name: "ALGOLIA_USAGE_API_KEY", kind: "ai", where: "mac", provider: "Algolia", group: "크레딧 동기화(이 맥 전용)", optional: true,
    feature: "크레딧 동기화 — Algolia Usage API 키(Grow 플랜은 403 미지원 시 수동 입력)", missing: "Algolia 자동 실측 동기화를 건너뜁니다",
    usage: { kind: "unavailable", reason: "요금제가 지원하면 동기화 실행 때 읽습니다", where: "Algolia 대시보드 › Settings › API Keys" }, expiryHint: "Algolia 키 화면에서 확인" },
];

export const KIND_LABEL = { reports: "PostHog 제보·로그", external: "서버 외부 API", ai: "서버 AI·검색", internal: "서버 내부 시크릿", app: "iOS 앱 키(서버 시크릿 아님)", custom: "직접 추가" };
export const USAGE_LABEL = { limit: "한도", unavailable: "확인 불가(콘솔 안내)", none: "관리 불필요" };

const BY_NAME = new Map(KEY_CATALOG.map((entry) => [entry.name, entry]));
export const CUSTOM_NAME = /^[A-Z][A-Z0-9_]{2,63}$/;

/** 직접 추가한 항목(store.custom)을 목록 모양으로. */
function customEntry(name, def) {
  return { name, kind: "custom", custom: true, where: def.where === "app" ? "app" : "server", provider: def.provider || "직접 추가", group: "직접 추가",
    feature: def.feature || "설명 없음(직접 추가한 칸)", missing: "아직 코드가 쓰지 않습니다(연동 전)", multiline: false,
    usage: { kind: "unavailable", reason: "연동 전", where: def.provider ? `${def.provider} 대시보드` : "공급자 대시보드" }, expiryHint: "공급자 화면에서 확인" };
}

export function allEntries(store = { custom: {} }) {
  const custom = Object.entries(store.custom ?? {}).filter(([name]) => !BY_NAME.has(name)).map(([name, def]) => customEntry(name, def));
  return [...KEY_CATALOG, ...custom];
}
export const knownKey = (name, store) => BY_NAME.get(name) ?? (store?.custom?.[name] ? customEntry(name, store.custom[name]) : null);

/** 직접 추가 칸 검사. 이름은 대문자·숫자·_, 목록에 있는 이름은 안 됨. */
export function checkCustom(body) {
  const name = String(body?.name ?? "").trim();
  const errors = [];
  if (!CUSTOM_NAME.test(name)) errors.push("이름은 대문자로 시작하는 대문자·숫자·_ 3~64자(예: AWS_ACCESS_KEY_ID)");
  else if (BY_NAME.has(name)) errors.push("이미 목록에 있는 이름입니다");
  const provider = typeof body?.provider === "string" ? body.provider.trim() : "";
  const feature = typeof body?.feature === "string" ? body.feature.trim() : "";
  if (provider.length > 60) errors.push("공급자는 60자까지");
  if (feature.length > 200) errors.push("설명은 200자까지");
  return { errors, name, def: { provider, feature, where: body?.where === "app" ? "app" : "server" } };
}

export const MAX_VALUE = 8192;
const DATE = /^\d{4}-\d{2}-\d{2}$/;

/** 끝 4자리만. 12자 미만은 끝도 보이지 않는다(짧은 값은 4자리만으로도 많이 드러남). */
export function maskValue(value) {
  if (typeof value !== "string" || !value) return null;
  const tail = value.replace(/\s+$/, "");
  return tail.length >= 12 ? `••••${tail.slice(-4)}` : "••••";
}

/** 값 검사. 오류 문구에 값을 넣지 않는다. */
export function checkValue(name, raw, store) {
  const entry = knownKey(name, store);
  if (!entry) return { error: "목록에 없는 키 이름입니다" };
  if (typeof raw !== "string") return { error: "값은 글자여야 합니다" };
  const value = entry.multiline ? raw.replace(/\r\n/g, "\n").trim() : raw.trim();
  if (!value) return { error: "값이 비어 있습니다(지우려면 「삭제」)" };
  if (name === "POSTHOG_PROJECT_ID" && !/^[1-9][0-9]{0,14}$/.test(value)) return { error: "Plan 프로젝트 번호를 숫자로 입력하세요" };
  if (name === "POSTHOG_QUERY_API_KEY" && (/^phc_/.test(value) || value.length < 16)) return { error: "Query Read 권한이 있는 조회 키를 입력하세요" };
  if (value.length > MAX_VALUE) return { error: `값이 너무 깁니다(${MAX_VALUE}자까지)` };
  if (!entry.multiline && /\s/.test(value)) return { error: "키 값에 공백·줄바꿈이 있습니다. 앞뒤 따옴표나 줄바꿈이 섞였는지 확인하세요" };
  // eslint-disable-next-line no-control-regex
  if (/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/.test(value)) return { error: "보이지 않는 제어 문자가 섞여 있습니다" };
  if (entry.multiline && !/^-----BEGIN [A-Z ]*PRIVATE KEY-----\n[\s\S]+\n-----END [A-Z ]*PRIVATE KEY-----$/.test(value)) return { error: ".p8 파일 내용 전체(BEGIN/END 줄 포함)를 붙여 넣으세요" };
  return { value };
}

/** 만료일 상태. expired | soon7 | soon30 | ok | none. 날짜는 이 맥 시간대의 그날 끝까지 유효로 본다. */
export function expiryState(expiresAt, now = new Date()) {
  if (!expiresAt || !DATE.test(expiresAt)) return { state: "none", days: null };
  const [y, m, d] = expiresAt.split("-").map(Number);
  const end = new Date(y, m - 1, d + 1); // 그날 자정 넘기 전까지
  const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const days = Math.round((new Date(y, m - 1, d) - today) / 86400000);
  if (now >= end) return { state: "expired", days };
  if (days <= 7) return { state: "soon7", days };
  if (days <= 30) return { state: "soon30", days };
  return { state: "ok", days };
}

export function checkMeta(body) {
  const errors = [];
  const expiresAt = body?.expiresAt === "" || body?.expiresAt === null || body?.expiresAt === undefined ? null : body.expiresAt;
  if (expiresAt !== null) {
    const ok = typeof expiresAt === "string" && DATE.test(expiresAt) && !Number.isNaN(Date.parse(`${expiresAt}T00:00:00Z`))
      && new Date(`${expiresAt}T00:00:00Z`).toISOString().slice(0, 10) === expiresAt;
    if (!ok) errors.push("만료일은 YYYY-MM-DD 날짜");
  }
  const note = typeof body?.note === "string" ? body.note.trim() : "";
  if (note.length > 200) errors.push("메모는 200자까지");
  return { errors, meta: { expiresAt, note } };
}

// ---- 파일 ----

export function readStore(file = KEYS_FILE) {
  try {
    const doc = JSON.parse(readFileSync(file, "utf8"));
    const obj = (v) => (v && typeof v === "object" && !Array.isArray(v) ? v : {});
    return { format: "bokki-admin-keys", schema: 1, keys: obj(doc?.keys), custom: obj(doc?.custom) };
  } catch { return { format: "bokki-admin-keys", schema: 1, keys: {}, custom: {} }; }
}

/** 임시 파일(600)에 쓰고 바꿔 끼운다. 폴더는 700. */
export function writeStore(store, file = KEYS_FILE) {
  mkdirSync(dirname(file), { recursive: true, mode: 0o700 });
  const tmp = `${file}.${process.pid}.tmp`;
  writeFileSync(tmp, JSON.stringify(store, null, 2) + "\n", { mode: 0o600 });
  chmodSync(tmp, 0o600);
  renameSync(tmp, file);
  chmodSync(file, 0o600);
}

/** 파일 권한(예: 0o600). 파일이 없으면 null. */
export function storeMode(file = KEYS_FILE) {
  try { return existsSync(file) ? statSync(file).mode & 0o777 : null; } catch { return null; }
}

// ---- 화면용 ----

/** 셸 큰따옴표 안에 넣을 수 있게 \ " $ ` 를 막는다(경로에 공백이 있어도 됨). */
export const shQuote = (text) => `"${String(text).replace(/(["\\$`])/g, "\\$1")}"`;
const CONSOLE_SCRIPT = join(HERE, "server.mjs");

/** 값이 들어가지 않는 `wrangler secret put` 명령. 설정 탭의 wrangler 설정 파일 경로를 그대로 붙인다. */
export function secretCommands(name, wranglerConfig) {
  const config = shQuote(wranglerConfig || "server/trip-relay/wrangler.local.toml");
  return { put: `npx wrangler secret put ${name} --config ${config}`, pipe: `node ${shQuote(CONSOLE_SCRIPT)} --print-key ${name} | npx wrangler secret put ${name} --config ${config}` };
}

/** 앱 빌드 설정(xcconfig)에 그 이름이 채워져 있는지. 값은 읽어도 내보내지 않고, 저장한 값과 같은지만 알려 준다. */
export function appBuildValue(xcconfigText, name) {
  if (typeof xcconfigText !== "string") return null;
  const line = xcconfigText.split("\n").find((l) => new RegExp(`^\\s*${name}\\s*=`).test(l));
  if (!line) return null;
  const value = line.split("=").slice(1).join("=").replace(/\/\/.*$/, "").trim();
  return value || null;
}

/** 원문 없이 화면에 보낼 한 줄. serverNames: wrangler secret list로 읽은 이름 집합(없으면 null). */
export function publicView(store, { now = new Date(), xcconfigText = null, serverNames = null, wranglerConfig = "" } = {}) {
  return allEntries(store).map((entry) => {
    const saved = store.keys[entry.name] ?? {};
    const value = typeof saved.value === "string" && saved.value ? saved.value : null;
    const view = {
      name: entry.name, kind: entry.kind, kindLabel: KIND_LABEL[entry.kind], custom: entry.custom === true, danger: entry.danger ?? null, optional: entry.optional === true,
      where: entry.where, group: entry.group, provider: entry.provider, feature: entry.feature, missing: entry.missing,
      multiline: entry.multiline === true, usage: { ...entry.usage, label: USAGE_LABEL[entry.usage.kind] }, usageRef: entry.usageRef ?? null, expiryHint: entry.expiryHint,
      hasValue: !!value, masked: maskValue(value), savedAt: saved.savedAt ?? null,
      expiresAt: saved.expiresAt ?? null, note: saved.note ?? "", expiry: expiryState(saved.expiresAt, now),
    };
    if (entry.where === "server") {
      const cmd = secretCommands(entry.name, wranglerConfig);
      view.apply = { how: "Cloudflare 시크릿 — 자동 배포하지 않음(대표 승인 뒤 터미널에서)",
        commands: [cmd.put, cmd.pipe, ...(entry.alsoApp ? [`${entry.name} = <같은 값>   # TaptionPlan/AppSecrets.local.xcconfig, 다시 빌드`] : [])] };
      view.onServer = serverNames ? serverNames.has(entry.name) : null;
    } else if (entry.kind === "reports") {
      view.apply = { how: "저장 후 제보·로그 메뉴를 다시 열면 적용됩니다.", commands: [] };
      view.onServer = null;
      view.masked = value ? "••••" : "";
    } else if (entry.where === "mac") {
      view.apply = { how: "이 맥 전용 — 크레딧 동기화에만 사용(서버 시크릿·앱에 올리지 않음)", commands: ["node tools/admin-console/credits-sync.mjs"] };
      view.onServer = null;
    } else {
      const built = appBuildValue(xcconfigText, entry.name);
      view.apply = { how: "앱 빌드 설정 TaptionPlan/AppSecrets.local.xcconfig(git 제외)에 직접 적고 다시 빌드(TestFlight는 대표 승인)", commands: [`${entry.name} = <키 값>`] };
      view.inAppBuild = built === null ? "empty" : value ? (built === value ? "same" : "different") : "filled";
    }
    return view;
  });
}

/** `wrangler secret list --format json` 출력에서 이름만. */
export function parseSecretList(output) {
  const start = output.indexOf("[");
  if (start < 0) return null;
  try {
    const list = JSON.parse(output.slice(start, output.lastIndexOf("]") + 1));
    return Array.isArray(list) ? new Set(list.map((item) => item?.name).filter((name) => typeof name === "string")) : null;
  } catch { return null; }
}

/**
 * 옛 저장소 밖 파일(~/.bokki-admin-console/keys.json)에서 한 번 옮겨 온다. 새 파일에 이미 있는 이름은 덮지 않는다.
 * 옛 파일은 지우지 않는다(대표가 확인 뒤 직접 지움). 돌려주는 값에 원문은 없다.
 */
export function migrateLegacy(file = KEYS_FILE, legacy = LEGACY_KEYS_FILE) {
  if (!existsSync(legacy) || legacy === file) return { migrated: 0, legacy: null };
  const old = readStore(legacy);
  const store = readStore(file);
  let migrated = 0;
  for (const [name, saved] of Object.entries(old.keys)) if (!store.keys[name]) { store.keys[name] = saved; migrated++; }
  for (const [name, def] of Object.entries(old.custom)) if (!store.custom[name]) { store.custom[name] = def; migrated++; }
  if (migrated) writeStore(store, file);
  return { migrated, legacy };
}
