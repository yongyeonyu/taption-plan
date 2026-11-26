// AWS Bedrock Converse 어댑터(AIG1122A01 Step 2 → QTA1124A01 12절에서 ai-models.js에서 옮김). 모양은 ai-providers/index.js 머리말.
import { bedrockConfig, converse } from "../bedrock.js";

const count = (v) => (Number.isFinite(v) && v >= 0 ? Math.round(v) : 0);

function toBedrockMessages(messages) {
  const out = [];
  const push = (role, block) => {
    const last = out.at(-1);
    if (last?.role === role) last.content.push(block); else out.push({ role, content: [block] });
  };
  for (const m of messages) {
    if (m.role === "user") push("user", { text: m.text });
    else if (m.role === "assistant") {
      if (m.text) push("assistant", { text: m.text });
      for (const call of m.toolCalls ?? []) push("assistant", { toolUse: { toolUseId: call.id, name: call.name, input: call.input } });
    } else if (m.role === "tool") for (const r of m.results) push("user", { toolResult: { toolUseId: r.id, content: [{ json: r.output }] } });
  }
  return out;
}

/** Amazon Nova는 도구 호출에 탐욕 디코딩(temperature 0·topK 1)을 권한다. 아니면 424 ModelErrorException(잘못된 도구 호출 형식)이 잦다. */
export const isNovaModel = (modelId) => /(^|[.:/])amazon\.nova-/.test(modelId);

async function callBedrock(config, { system, messages, tools, maxTokens, temperature }, options) {
  const nova = isNovaModel(config.modelId);
  const body = {
    system: [{ text: system }],
    messages: toBedrockMessages(messages),
    inferenceConfig: { maxTokens, temperature: nova ? 0 : temperature },
    toolConfig: { tools: tools.map((t) => ({ toolSpec: { name: t.name, description: t.description, inputSchema: { json: t.schema } } })), toolChoice: { any: {} } },
    ...(nova ? { additionalModelRequestFields: { inferenceConfig: { topK: 1 } } } : {}),
  };
  const started = Date.now();
  let result = await converse(config, body, options);
  // 424(모델이 낸 답 형식 오류)는 일시적이라 한 번만 다시 부른다. 다른 실패는 다음 공급자로 넘긴다.
  if (!result.ok && result.upstreamStatus === 424) {
    // 다시 부를 때도 처음 받은 시간 안에서만.
    result = await converse(config, body, options.timeoutMs ? { ...options, timeoutMs: Math.max(0, options.timeoutMs - (Date.now() - started)) } : options);
  }
  if (!result.ok) return result;
  const content = Array.isArray(result.output?.output?.message?.content) ? result.output.output.message.content : [];
  const toolCalls = content.filter((b) => b?.toolUse && typeof b.toolUse.input === "object" && b.toolUse.input !== null)
    .map((b) => ({ id: String(b.toolUse.toolUseId ?? ""), name: String(b.toolUse.name ?? ""), input: b.toolUse.input }));
  const text = content.map((b) => (typeof b?.text === "string" ? b.text : "")).join("").trim();
  const usage = result.output?.usage ?? {};
  return { ok: true, toolCalls, text, stopReason: String(result.output?.stopReason ?? ""), usage: { inputTokens: count(usage.inputTokens), outputTokens: count(usage.outputTokens) } };
}

export const bedrockAdapter = Object.freeze({
  id: "bedrock",
  label: "AWS Bedrock",
  configured: bedrockConfig,
  model: (config) => config.modelId, // 단가표(ai-pricing.js)의 열쇠
  call: callBedrock,
});
