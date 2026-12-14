// 운영자 점검(AIG1123A01): 서버 AI 공급자와 TourAPI가 지금 키로 실제로 답하는지 한 번씩 불러 본다.
// 운영자 토큰 길(ai-core adminRoute) 안에서만 돈다. 돌려주는 것은 공급자 이름·성공 여부·상태·걸린 시간·키 출처 이름뿐이다.
// 키 값·상류 본문·모델 답 내용은 돌려주지도 기록하지도 않는다.
import { azureConfig, callModel } from "./ai-models.js";
import { bedrockConfig } from "./bedrock.js";
import { recordAiUsage } from "./ai-usage.js";

const TOUR_URL = "https://apis.data.go.kr/B551011/KorService2/searchKeyword2";

/** 장소 도구가 쓸 TourAPI 키. 따로 없으면 같은 공공데이터포털 키(TAGO_SERVICE_KEY)를 쓴다. */
export function tourKey(env) {
  const own = env.TOUR_API_KEY?.trim();
  if (own) return { key: own, source: "TOUR_API_KEY" };
  const shared = env.TAGO_SERVICE_KEY?.trim();
  return shared ? { key: shared, source: "TAGO_SERVICE_KEY" } : null;
}

const PING_TOOL = { name: "pong", description: "Answer the health check.", schema: { type: "object", properties: { ok: { type: "boolean" } }, required: ["ok"] } };

async function pingModel(name, config, fetcher, now, db) {
  const started = Date.now();
  const result = await callModel([{ name, config }], {
    system: "Health check. Call the pong tool with ok=true.",
    messages: [{ role: "user", text: "ping" }],
    tools: [PING_TOOL], maxTokens: 32, temperature: 0,
  }, { fetcher, now, timeoutMs: 15_000 });
  // CRD1214A02: 점검 왕복도 사용량 표에 `ping`으로 남긴다(관문 지출 spend_month에는 넣지 않는다, 전과 같음).
  await recordAiUsage(db, now, { path: "ping", rounds: result.ok ? [{ provider: name, model: result.model, usage: result.usage }] : [], failed: !result.ok });
  return {
    provider: name, ok: result.ok === true, ms: Date.now() - started,
    ...(name === "bedrock" ? { region: config.region, model: config.modelId } : { deployment: config.deployment }),
    ...(result.ok ? { toolCalled: (result.toolCalls ?? []).some((c) => c.name === PING_TOOL.name) } : { status: result.status ?? null, error: result.error ?? null }),
  };
}

async function pingTour(env, fetcher) {
  const found = tourKey(env);
  if (!found) return { ok: false, keySource: null, error: "no_key" };
  const target = new URL(TOUR_URL);
  for (const [name, value] of [["serviceKey", found.key], ["MobileOS", "IOS"], ["MobileApp", "BOKKIPlan"], ["_type", "json"], ["numOfRows", "1"], ["pageNo", "1"], ["keyword", "경복궁"]]) target.searchParams.set(name, value);
  const started = Date.now();
  try {
    const response = await fetcher(target);
    const ms = Date.now() - started;
    let body = null;
    try { body = await response.json(); } catch { body = null; }
    const code = body?.response?.header?.resultCode ?? null;
    const items = body?.response?.body?.items?.item;
    const ok = response.ok && code === "0000";
    // 공공데이터포털은 활용 신청하지 않은 서비스에 JSON이 아닌 오류(401·SERVICE_KEY_IS_NOT_REGISTERED)를 준다.
    return { ok, keySource: found.source, status: response.status, resultCode: code, results: Array.isArray(items) ? items.length : 0, ms, ...(ok ? {} : { error: body ? "upstream_error" : "upstream_not_json" }) };
  } catch {
    return { ok: false, keySource: found.source, error: "network", ms: Date.now() - started };
  }
}

/** GET /ai/admin/ping: 설정된 공급자를 하나씩(폴백 없이) 부르고 TourAPI를 한 번 찾는다. */
export async function pingRoute(env, { fetcher = env.FETCH ?? fetch, now = Date.now() } = {}) {
  const bedrock = bedrockConfig(env), azure = azureConfig(env);
  const models = [];
  const db = env.RELAY_DB ?? null;
  if (bedrock) models.push(await pingModel("bedrock", bedrock, fetcher, now, db));
  if (azure) models.push(await pingModel("azure", azure, fetcher, now, db));
  return {
    format: "bokki-ai-ping", version: 1,
    configured: { bedrock: Boolean(bedrock), azure: Boolean(azure) },
    models,
    tour: await pingTour(env, fetcher),
  };
}
