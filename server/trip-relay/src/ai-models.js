// AIG1122A01 Step 2: 서버 AI 두뇌 묶음. AWS Bedrock(우선) → Azure OpenAI(보조·이중화) 순서로 부른다(설계서 2절 3).
// 두 공급자의 도구 호출 모양을 하나로 맞춘다. 내부 메시지:
//   { role: "user", text } | { role: "assistant", text?, toolCalls?: [{ id, name, input }] } | { role: "tool", results: [{ id, output }] }
// QTA1124A01 12절: 공급자별 호출은 `ai-providers/` 어댑터로 옮겼다. 이 파일은 순서 목록과 차례로 부르기만 한다.
// 키·상류 본문은 기록하지도 돌려주지도 않는다.
import { adapterFor, providerOrder } from "./ai-providers/index.js";

export { AZURE_API_VERSION, azureConfig } from "./ai-providers/azure.js";
export { isNovaModel } from "./ai-providers/bedrock.js";

/** 쓸 수 있는 공급자 목록(부를 순서). env `AI_PROVIDER_ORDER`가 없으면 bedrock → azure. */
export function providers(env) {
  const out = [];
  for (const id of providerOrder(env)) {
    const config = adapterFor(id).configured(env);
    if (config) out.push({ name: id, config });
  }
  return out;
}

/** 운영 레버로 거른 목록. Azure는 `azure_fallback`을 켠 때만 부른다(순서가 앞이어도, Azure뿐이어도 같다). */
export const usableProviders = (list, config) => list.filter(({ name }) => name !== "azure" || config?.azure_fallback === true);

/** 남은 시간이 이보다 짧으면 공급자를 더 부르지 않는다. */
export const MIN_ATTEMPT_MS = 1_500;
const ATTEMPT_MS = 25_000; // 어댑터 기본 상한과 같다

/**
 * 공급자를 차례로 부른다. 앞 공급자가 실패(상류 오류·한도)하면 다음 공급자로 넘어간다.
 * 돌려주는 값: { ok: true, provider, model, toolCalls, text, stopReason, usage } 또는 마지막 실패.
 * model은 단가표(ai-pricing.js)의 열쇠다(Bedrock은 모델 ID, Azure는 `azure:<배포>`).
 * options.deadline(Date.now() 기준 ms)이 있으면 남은 시간을 남은 공급자 수로 나눠 쓰고, 다 쓰면 504 `ai_timeout`.
 */
export async function callModel(list, request, options = {}) {
  const timedOut = { ok: false, status: 504, error: "ai_timeout" };
  let last = { ok: false, status: 503, error: "ai_unavailable" };
  const usable = list.filter(({ name }) => adapterFor(name));
  for (const [index, { name, config }] of usable.entries()) {
    const adapter = adapterFor(name);
    let each = options;
    if (options.deadline) {
      const share = Math.floor((options.deadline - Date.now()) / (usable.length - index));
      if (share < MIN_ATTEMPT_MS) return timedOut;
      each = { ...options, timeoutMs: Math.min(ATTEMPT_MS, share) };
    }
    const result = await adapter.call(config, request, each);
    if (result.ok) return { ...result, provider: name, model: adapter.model(config) };
    last = result;
  }
  return options.deadline && options.deadline - Date.now() < MIN_ATTEMPT_MS ? timedOut : last;
}
