// CRD1128A01 1-2: 서버 AI 왕복을 날(UTC)·공급자·모델·길별로 합친다(`ai_usage_daily`, migrations/0008).
// 관문의 지출(spend_month, ai-core.js addSpend)은 그대로 정본이다. 이 표는 어느 길·모델이 얼마나 썼는지 나눠 보는 용도이고,
// 쓰다 실패해도(표가 아직 없음 등) 응답을 막지 않는다. 대화·명령 내용, 기기·사용자 식별자는 담지 않는다.
import { estimateMicros } from "./ai-pricing.js";

export const AI_USAGE_PATHS = Object.freeze(["command", "converse", "fallback", "ping"]);
/** 사용량·스냅샷·경고 행을 남겨 두는 날 수(설계서 6절). */
export const CREDIT_KEEP_DAYS = 800;

const count = (value) => (Number.isFinite(value) && value > 0 ? Math.round(value) : 0);

/** 왕복의 공급자 이름. 왕복에 적혀 있으면 그것, 없으면 단가표 열쇠 모양으로 가린다(Azure는 `azure:<배포>`). */
export function providerOf(round) {
  if (typeof round?.provider === "string" && round.provider) return round.provider;
  const model = typeof round?.model === "string" ? round.model : "";
  if (model.startsWith("azure:")) return "azure";
  if (/^(us\.|eu\.|apac\.)?(amazon|anthropic|meta|mistral|cohere)\./.test(model)) return "bedrock";
  return "unknown";
}

/**
 * 같은 날·공급자·모델에 묶은 합. 시험과 기록이 같이 쓴다.
 * `failed`면 그 요청이 실패한 것이다: 이미 끝난 왕복은 그대로 세고 실패 1건을 마지막 왕복의 줄에 더한다.
 * 첫 왕복부터 실패해 왕복이 없으면 공급자·모델 `unknown` 줄에 실패 1건만 남긴다.
 */
export function usageRows(now, path, rounds, failed = false) {
  const day = new Date(now).toISOString().slice(0, 10);
  const groups = new Map();
  let last = null;
  for (const round of rounds ?? []) {
    const provider = providerOf(round);
    const model = typeof round?.model === "string" && round.model ? round.model : "unknown";
    const key = `${provider}\u0000${model}`;
    const row = groups.get(key) ?? { day, provider, model, path, calls: 0, failed: 0, input_tokens: 0, output_tokens: 0, micros: 0, unpriced_calls: 0 };
    row.calls += 1;
    row.input_tokens += count(round?.usage?.inputTokens);
    row.output_tokens += count(round?.usage?.outputTokens);
    const micros = estimateMicros(round?.model, round?.usage);
    if (micros === null) row.unpriced_calls += 1; else row.micros += micros;
    groups.set(key, row);
    last = row;
  }
  if (failed) {
    if (!last) {
      last = { day, provider: "unknown", model: "unknown", path, calls: 0, failed: 0, input_tokens: 0, output_tokens: 0, micros: 0, unpriced_calls: 0 };
      groups.set("unknown\u0000unknown", last);
    }
    last.failed += 1;
  }
  return [...groups.values()];
}

/** 왕복들을 그날 합계에 더한다. 모르는 길·빈 목록·DB 없음은 아무것도 하지 않는다. 실패는 삼킨다. */
export async function recordAiUsage(db, now, { path, rounds, failed = false } = {}) {
  if (!db || !AI_USAGE_PATHS.includes(path) || !Array.isArray(rounds) || (!rounds.length && !failed)) return;
  try {
    for (const row of usageRows(now, path, rounds, failed)) {
      await db.prepare(
        "INSERT INTO ai_usage_daily (day, provider, model, path, calls, failed, input_tokens, output_tokens, micros, unpriced_calls) "
        + "VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10) "
        + "ON CONFLICT(day, provider, model, path) DO UPDATE SET calls = calls + excluded.calls, failed = failed + excluded.failed, "
        + "input_tokens = input_tokens + excluded.input_tokens, output_tokens = output_tokens + excluded.output_tokens, "
        + "micros = micros + excluded.micros, unpriced_calls = unpriced_calls + excluded.unpriced_calls",
      ).bind(row.day, row.provider, row.model, row.path, row.calls, row.failed, row.input_tokens, row.output_tokens, row.micros, row.unpriced_calls).run();
    }
  } catch {
    // 사용량 표는 보조 기록이다(마이그레이션 전이면 표가 없다). 응답과 지출 정본을 막지 않는다.
  }
}
