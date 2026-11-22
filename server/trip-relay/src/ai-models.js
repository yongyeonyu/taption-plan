// AIG1122A01 Step 2: 서버 AI 두뇌 묶음. AWS Bedrock(우선) → Azure OpenAI(보조·이중화) 순서로 부른다(설계서 2절 3).
// 두 공급자의 도구 호출 모양을 하나로 맞춘다. 내부 메시지:
//   { role: "user", text } | { role: "assistant", text?, toolCalls?: [{ id, name, input }] } | { role: "tool", results: [{ id, output }] }
// 키·상류 본문은 기록하지도 돌려주지도 않는다.
import { bedrockConfig, converse } from "./bedrock.js";

export const AZURE_API_VERSION = "2024-10-21";
const AZURE_HOST = /^https:\/\/[a-z0-9-]{2,64}\.(openai\.azure\.com|cognitiveservices\.azure\.com)$/;
const DEPLOYMENT = /^[A-Za-z0-9._-]{1,64}$/;

/** Azure 비밀이 다 있고 모양이 맞으면 설정, 아니면 null. */
export function azureConfig(env) {
  const endpoint = env.AZURE_OPENAI_ENDPOINT?.trim().replace(/\/+$/, "");
  const apiKey = env.AZURE_OPENAI_API_KEY?.trim();
  const deployment = env.AZURE_OPENAI_DEPLOYMENT?.trim();
  if (!endpoint || !AZURE_HOST.test(endpoint) || !apiKey || !deployment || !DEPLOYMENT.test(deployment)) return null;
  return { endpoint, apiKey, deployment };
}

/** 쓸 수 있는 공급자 목록(부를 순서). */
export function providers(env) {
  const out = [];
  const bedrock = bedrockConfig(env);
  if (bedrock) out.push({ name: "bedrock", config: bedrock });
  const azure = azureConfig(env);
  if (azure) out.push({ name: "azure", config: azure });
  return out;
}

// MARK: Bedrock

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
  let result = await converse(config, body, options);
  // 424(모델이 낸 답 형식 오류)는 일시적이라 한 번만 다시 부른다. 다른 실패는 다음 공급자로 넘긴다.
  if (!result.ok && result.upstreamStatus === 424) result = await converse(config, body, options);
  if (!result.ok) return result;
  const content = Array.isArray(result.output?.output?.message?.content) ? result.output.output.message.content : [];
  const toolCalls = content.filter((b) => b?.toolUse && typeof b.toolUse.input === "object" && b.toolUse.input !== null)
    .map((b) => ({ id: String(b.toolUse.toolUseId ?? ""), name: String(b.toolUse.name ?? ""), input: b.toolUse.input }));
  const text = content.map((b) => (typeof b?.text === "string" ? b.text : "")).join("").trim();
  const usage = result.output?.usage ?? {};
  return { ok: true, toolCalls, text, stopReason: String(result.output?.stopReason ?? ""), usage: { inputTokens: count(usage.inputTokens), outputTokens: count(usage.outputTokens) } };
}

// MARK: Azure OpenAI

function toAzureMessages(system, messages) {
  const out = [{ role: "system", content: system }];
  for (const m of messages) {
    if (m.role === "user") out.push({ role: "user", content: m.text });
    else if (m.role === "assistant") out.push({ role: "assistant", content: m.text ?? null, ...(m.toolCalls?.length ? { tool_calls: m.toolCalls.map((c) => ({ id: c.id, type: "function", function: { name: c.name, arguments: JSON.stringify(c.input) } })) } : {}) });
    else if (m.role === "tool") for (const r of m.results) out.push({ role: "tool", tool_call_id: r.id, content: JSON.stringify(r.output) });
  }
  return out;
}

async function callAzure(config, { system, messages, tools, maxTokens, temperature }, { fetcher = fetch, timeoutMs = 25_000 } = {}) {
  const url = `${config.endpoint}/openai/deployments/${encodeURIComponent(config.deployment)}/chat/completions?api-version=${AZURE_API_VERSION}`;
  const body = JSON.stringify({
    messages: toAzureMessages(system, messages), max_tokens: maxTokens, temperature,
    tools: tools.map((t) => ({ type: "function", function: { name: t.name, description: t.description, parameters: t.schema } })), tool_choice: "required",
  });
  let response;
  try { response = await fetcher(url, { method: "POST", headers: { "api-key": config.apiKey, "content-type": "application/json" }, body, signal: AbortSignal.timeout?.(timeoutMs) }); }
  catch { return { ok: false, status: 502, error: "upstream_failed" }; }
  if (!response.ok) {
    try { await response.body?.cancel(); } catch { /* 읽지 않는다 */ }
    if (response.status === 429) return { ok: false, status: 429, error: "upstream_throttled" };
    if (response.status === 401 || response.status === 403) return { ok: false, status: 502, error: "upstream_denied" };
    return { ok: false, status: 502, error: "upstream", upstreamStatus: response.status };
  }
  let output;
  try { output = await response.json(); } catch { return { ok: false, status: 502, error: "upstream_bad_json" }; }
  const message = output?.choices?.[0]?.message ?? {};
  const toolCalls = (Array.isArray(message.tool_calls) ? message.tool_calls : []).map((c) => {
    let input = null;
    try { input = JSON.parse(c?.function?.arguments ?? "null"); } catch { input = null; }
    return { id: String(c?.id ?? ""), name: String(c?.function?.name ?? ""), input };
  }).filter((c) => c.input && typeof c.input === "object");
  const usage = output?.usage ?? {};
  return { ok: true, toolCalls, text: typeof message.content === "string" ? message.content.trim() : "", stopReason: String(output?.choices?.[0]?.finish_reason ?? ""), usage: { inputTokens: count(usage.prompt_tokens), outputTokens: count(usage.completion_tokens) } };
}

const count = (v) => (Number.isFinite(v) && v >= 0 ? Math.round(v) : 0);

/**
 * 공급자를 차례로 부른다. 앞 공급자가 실패(상류 오류·한도)하면 다음 공급자로 넘어간다.
 * 돌려주는 값: { ok: true, provider, toolCalls, text, stopReason, usage } 또는 마지막 실패.
 */
export async function callModel(list, request, options = {}) {
  let last = { ok: false, status: 503, error: "ai_unavailable" };
  for (const { name, config } of list) {
    const result = name === "bedrock" ? await callBedrock(config, request, options) : await callAzure(config, request, options);
    if (result.ok) return { ...result, provider: name };
    last = result;
  }
  return last;
}
