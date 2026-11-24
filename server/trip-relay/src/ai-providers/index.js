// QTA1124A01 12절: 서버 AI 공급자 어댑터 목록. 라우트(ai-gateway.js·assist.js)는 공급자 이름을 다루지 않고 ai-models.js의 callModel만 부른다.
// 어댑터 모양: { id, label, configured(env) → 설정 | null, model(config) → 단가표 열쇠, call(config, request, options) → 결과 }
//   request: { system, messages, tools, maxTokens, temperature } (내부 메시지 모양은 ai-models.js 머리말)
//   결과:    { ok: true, toolCalls, text, stopReason, usage: { inputTokens, outputTokens } } | { ok: false, status, error, … }
// 부를 순서는 env `AI_PROVIDER_ORDER`(쉼표, 예: "bedrock,azure")로만 바꾼다. 비어 있거나 모르는 이름뿐이면 지금과 같이 bedrock → azure.
// 실제 공급자 전환은 하지 않는다(대표 결정 사항). workers-ai는 자리만 있고 꺼져 있다.
import { azureAdapter } from "./azure.js";
import { bedrockAdapter } from "./bedrock.js";
import { workersAiAdapter } from "./workers-ai.js";

export const ADAPTERS = Object.freeze([bedrockAdapter, azureAdapter, workersAiAdapter]);
export const DEFAULT_ORDER = Object.freeze(["bedrock", "azure"]);

export const adapterFor = (id) => ADAPTERS.find((adapter) => adapter.id === id) ?? null;

/** env에서 읽은 부를 순서(어댑터 ID 목록, 중복 없음). */
export function providerOrder(env) {
  const asked = typeof env.AI_PROVIDER_ORDER === "string" ? env.AI_PROVIDER_ORDER.split(",").map((s) => s.trim()).filter(Boolean) : [];
  const known = [...new Set(asked)].filter((id) => adapterFor(id));
  return known.length ? known : [...DEFAULT_ORDER];
}
