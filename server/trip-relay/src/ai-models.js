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

/**
 * 공급자를 차례로 부른다. 앞 공급자가 실패(상류 오류·한도)하면 다음 공급자로 넘어간다.
 * 돌려주는 값: { ok: true, provider, model, toolCalls, text, stopReason, usage } 또는 마지막 실패.
 * model은 단가표(ai-pricing.js)의 열쇠다(Bedrock은 모델 ID, Azure는 `azure:<배포>`).
 */
export async function callModel(list, request, options = {}) {
  let last = { ok: false, status: 503, error: "ai_unavailable" };
  for (const { name, config } of list) {
    const adapter = adapterFor(name);
    if (!adapter) continue;
    const result = await adapter.call(config, request, options);
    if (result.ok) return { ...result, provider: name, model: adapter.model(config) };
    last = result;
  }
  return last;
}
