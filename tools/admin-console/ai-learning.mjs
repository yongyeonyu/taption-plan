// AIG1122A01 Step 5: 복희 AI 야간 학습(설계서 4·10절 C) — 운영자 맥에서만 돈다.
//   1) 서버 /ai/admin/learning에서 봉인된 학습 기록·오답 노트를 받는다(운영자 토큰).
//   2) 이 맥의 AI_LEARNING_KEY로 푼다(서버와 같은 HKDF·AES-GCM). 풀린 내용은 디스크에 쓰지 않는다.
//   3) 가게 이름·분류를 모아 `claude -p`(구독 로그인, 도구 없음, 임시 폴더)에게 가맹점 규칙 후보를 묻는다.
//   4) 후보만 /ai/admin/rules로 올린다. 승인(active)은 운영 페이지에서 사람이 한다.
// 실행: node tools/admin-console/ai-learning-nightly.mjs [--dry-run] — 또는 운영 페이지 [AI 현황 · 학습] › 「야간 학습 지금 돌리기」.
import { execFile } from "node:child_process";
import { webcrypto } from "node:crypto";
import { tmpdir } from "node:os";

const enc = new TextEncoder();
export const NIGHTLY_LIMITS = { pages: 10, perPage: 500, minHits: 2, maxCandidates: 100, promptItems: 300, utterances: 20, utteranceExamples: 3 };
export const CATEGORIES = ["food", "cafe", "transport", "shopping", "living", "health", "culture", "travel", "lodging", "education", "gift", "salary", "other"];

/** 운영자 길 하나 부르기. 실패는 {ok:false, reason, message}. */
export async function adminCall(config, store, path, { method = "GET", body } = {}, fetcher = fetch) {
  if (!config?.host) return { ok: false, reason: "no_host", message: "설정에 서버 주소가 없습니다." };
  const token = store.keys?.CLASSIFIER_ADMIN_TOKEN?.value;
  if (!token) return { ok: false, reason: "no_token", message: "API 키 탭에 CLASSIFIER_ADMIN_TOKEN을 저장하면 읽을 수 있습니다." };
  let response;
  try {
    response = await fetcher(`https://${config.host}${path}`, {
      method, headers: { authorization: `Bearer ${token}`, "cache-control": "no-cache", ...(body ? { "content-type": "application/json" } : {}) },
      body: body ? JSON.stringify(body) : undefined,
    });
  } catch (error) { return { ok: false, reason: "offline", message: `서버에 연결하지 못했습니다(${error.cause?.code ?? error.message}).` }; }
  if (response.status === 404) return { ok: false, reason: "not_deployed", message: "서버에 이 기능이 아직 배포되지 않았습니다(배포와 D1 마이그레이션 0004 뒤에 보입니다)." };
  if (response.status === 401) return { ok: false, reason: "unauthorized", message: "서버의 운영자 토큰과 저장한 값이 다릅니다." };
  if (response.status === 503) return { ok: false, reason: "unavailable", message: "서버에 운영자 토큰이나 D1 저장소가 아직 없습니다." };
  const data = await response.json().catch(() => null);
  // 422 errors는 글자 목록(옛 길)이거나 {index, field} 목록(크레딧 길)이다.
  const errorText = Array.isArray(data?.errors) ? data.errors.map((e) => (typeof e === "string" ? e : [e?.index, e?.field].filter((v) => v !== undefined).join(":"))).join(", ") : "";
  if (!response.ok) return { ok: false, reason: "failed", message: `서버가 ${response.status}로 답했습니다${errorText ? `: ${errorText}` : ""}.` };
  return { ok: true, data };
}

async function learningKey(secret) {
  const material = await webcrypto.subtle.importKey("raw", enc.encode(secret), "HKDF", false, ["deriveKey"]);
  return webcrypto.subtle.deriveKey({ name: "HKDF", hash: "SHA-256", salt: enc.encode("bokki-ai-learning-v1"), info: enc.encode("ai-learning") },
    material, { name: "AES-GCM", length: 256 }, false, ["decrypt"]);
}

/** 봉인 하나를 푼다. 못 풀면 null(키가 바뀌었거나 깨짐). */
export async function openEvent(key, event) {
  try {
    const plain = await webcrypto.subtle.decrypt({ name: "AES-GCM", iv: Buffer.from(event.sealed.iv, "base64"), additionalData: enc.encode(`ai-learning|${event.id}`) },
      key, Buffer.from(event.sealed.ct, "base64"));
    return JSON.parse(new TextDecoder().decode(plain));
  } catch { return null; }
}

/** 오답 노트 한 줄을 푼다. 서버는 칸마다 따로 봉인한다(AAD: ai-feedback|user_hash|created_at|칸). 봉인 전 옛 줄은 그대로, 못 풀면 null. */
export async function openNote(key, note) {
  const sealed = (value) => typeof value?.iv === "string" && typeof value?.ct === "string";
  if (!sealed(note?.ai_output) && !sealed(note?.user_corrected_output)) return note;
  const open = async (field) => {
    if (!sealed(note[field])) return note[field] ?? null;
    try {
      const plain = await webcrypto.subtle.decrypt({ name: "AES-GCM", iv: Buffer.from(note[field].iv, "base64"),
        additionalData: enc.encode(`ai-feedback|${note.user_hash}|${note.created_at}|${field}`) }, key, Buffer.from(note[field].ct, "base64"));
      return JSON.parse(new TextDecoder().decode(plain));
    } catch { return undefined; }
  };
  const aiOutput = await open("ai_output"), corrected = await open("user_corrected_output");
  if (aiOutput === undefined || corrected === undefined) return null;
  return { ...note, ai_output: aiOutput, user_corrected_output: corrected };
}

/** 가게 이름별로 분류 표를 센다. 오답 노트의 고친 분류는 3배로 친다(사람이 고친 것). */
export function aggregate(patterns, feedback) {
  const byTitle = new Map();
  const add = (title, category, weight) => {
    if (typeof title !== "string" || !title.trim() || !CATEGORIES.includes(category)) return;
    const key = title.trim();
    const row = byTitle.get(key) ?? { title: key, hits: 0, categories: {} };
    row.hits += weight;
    row.categories[category] = (row.categories[category] ?? 0) + weight;
    byTitle.set(key, row);
  };
  for (const p of patterns) for (const a of p?.actions ?? []) if (a.action === "addExpense") add(a.title, a.category, 1);
  for (const f of feedback) add(f.user_corrected_output?.title ?? f.ai_output?.title, f.user_corrected_output?.category, 3);
  const intents = {};
  for (const p of patterns) intents[p?.intent ?? "other"] = (intents[p?.intent ?? "other"] ?? 0) + 1;
  const execution = {};
  for (const p of patterns) execution[p?.execution ?? "none"] = (execution[p?.execution ?? "none"] ?? 0) + 1;
  return { merchants: [...byTitle.values()].sort((a, b) => b.hits - a.hits), intents, execution, events: patterns.length, corrections: feedback.length };
}

/** 말 앞부분 두 낱말(공백·문장부호 정리, 숫자는 이미 #). 같은 꼴의 실패를 묶는다. */
export const utteranceShape = (text) => (typeof text === "string" ? text.replace(/[.,!?~·]+/g, " ").replace(/\s+/g, " ").trim().split(" ").slice(0, 2).join(" ") : "");

/**
 * AIG1126A01 [29]: 서버 AI가 처리하지 못한 말(뜻을 못 잡음·실행 없음·확인으로 넘김)과 음성을 다시 말한 기록을 꼴별로 센다.
 * 프롬프트·기기 규칙을 고칠 때 볼 보고용이다. 서버로 올리지 않고 결과 화면에만 보인다(원문은 이미 숫자를 가린 짧은 말).
 */
export function utterancePatterns(patterns, feedback) {
  const groups = new Map();
  const add = (shape, reason, example, fixed) => {
    if (!shape) return;
    const row = groups.get(shape) ?? { shape, count: 0, reasons: {}, examples: [], fixedAs: {} };
    row.count++;
    row.reasons[reason] = (row.reasons[reason] ?? 0) + 1;
    if (example && row.examples.length < NIGHTLY_LIMITS.utteranceExamples && !row.examples.includes(example)) row.examples.push(example);
    if (fixed) row.fixedAs[fixed] = (row.fixedAs[fixed] ?? 0) + 1;
    groups.set(shape, row);
  };
  for (const p of patterns) {
    if (p?.kind !== "command" || typeof p.text !== "string") continue;
    const reason = p.intent === "unknown" || p.intent === "other" ? "intent"
      : !(p.actions?.length) && p.execution !== "answer" ? "no_action"
      : p.execution === "confirm" ? "confirm" : null;
    if (reason) add(utteranceShape(p.text), reason, p.text.slice(0, 60));
  }
  for (const f of feedback) {
    if (f?.task_type !== "voice_retry") continue;
    const heard = f.ai_output?.text, said = f.user_corrected_output?.text;
    add(utteranceShape(heard ?? said), "voice_retry", typeof heard === "string" ? `${heard.slice(0, 40)} → ${String(said ?? "").slice(0, 40)}` : null, f.user_corrected_output?.action);
  }
  const list = [...groups.values()].sort((a, b) => b.count - a.count || a.shape.localeCompare(b.shape)).slice(0, NIGHTLY_LIMITS.utterances);
  // 프롬프트 후보: 같은 꼴로 minHits번 넘게 실패한 것. 다시 말해 고친 동작이 모이면 「이 꼴은 이 동작」, 아니면 예시 추가 검토.
  const prompts = list.filter((g) => g.count >= NIGHTLY_LIMITS.minHits).map((g) => {
    const [action] = Object.entries(g.fixedAs).sort((a, b) => b[1] - a[1])[0] ?? [];
    const example = g.examples[0] ?? g.shape;
    return action ? `「${g.shape} …」 꼴의 말은 ${action}로 처리(예: ${example})` : `「${g.shape} …」 꼴을 ${g.count}번 처리하지 못함(예: ${example}) — 예시 추가 검토`;
  });
  return { groups: list, prompts };
}

const NIGHTLY_PROMPT = [
  "You maintain the shared merchant dictionary of the BOKKI Plan ledger app (Korea). Input on stdin is JSON {merchants:[{title, hits, categories:{category:count}}], categories:[...]}.",
  "Titles are shop names as written on payment texts or said by users; digits were replaced by #.",
  "Propose rules only for real businesses that appear consistently in one category. Skip person names, generic words (e.g. 결제, 카드, 승인), and anything that looks like an address or account.",
  "For each rule give pattern (a lowercase substring that identifies the shop, 2~40 chars, no # if avoidable), title (clean display name, <=40 chars), category (one of the given list) and confidence (0~1).",
  "Output only JSON {\"rules\":[...]} with no code fences.",
].join(" ");

export function runClaudeRules(input) {
  return new Promise((resolveRun, reject) => {
    const child = execFile("claude", ["-p", "--model", "sonnet", "--tools", "", "--no-session-persistence", "--system-prompt", NIGHTLY_PROMPT],
      { cwd: tmpdir(), timeout: 180_000, maxBuffer: 4 << 20 }, (error, stdout) => (error ? reject(error) : resolveRun(stdout)));
    child.stdin.end(input);
  });
}

/** 패턴마다 가게 이름(소문자)에 든 횟수의 합. 0인 것은 뺀다. */
export function ruleHits(patterns, merchants) {
  return patterns.map((pattern) => ({
    pattern, hits: merchants.reduce((sum, m) => sum + (m.title.toLowerCase().includes(pattern) ? m.hits : 0), 0),
  })).filter((r) => r.hits > 0);
}

/** claude가 낸 후보를 서버 규칙과 같은 모양으로 거른다. */
export function cleanCandidates(raw) {
  let parsed;
  try { parsed = JSON.parse(String(raw).trim().replace(/^```(?:json)?\s*|\s*```$/g, "")); } catch { return []; }
  const seen = new Set();
  return (Array.isArray(parsed?.rules) ? parsed.rules : []).map((r) => ({
    pattern: typeof r?.pattern === "string" ? r.pattern.trim().toLowerCase() : "",
    title: typeof r?.title === "string" ? r.title.trim() : "",
    category: r?.category, confidence: Number.isFinite(r?.confidence) ? Math.min(1, Math.max(0, r.confidence)) : 0.5, source: "claude_nightly",
  })).filter((r) => r.pattern.length >= 2 && r.pattern.length <= 40 && !/\d{3,}|@|\*/.test(r.pattern) && r.title && r.title.length <= 40
    && CATEGORIES.includes(r.category) && !seen.has(r.pattern) && seen.add(r.pattern)).slice(0, NIGHTLY_LIMITS.maxCandidates);
}

/**
 * 야간 학습 한 번. since(ms)부터 받은 기록을 처리하고 다음 since를 돌려준다.
 * dryRun이면 후보를 올리지 않는다. 결과에는 집계 숫자와 후보만 있고 풀린 원문은 없다.
 */
export async function runNightly({ config, store, since = 0, cursors = null, dryRun = false, fetcher = fetch, runner = runClaudeRules, log = () => {} }) {
  const secret = store.keys?.AI_LEARNING_KEY?.value;
  if (!secret || secret.length < 32) return { ok: false, reason: "no_key", message: "API 키 탭에 AI_LEARNING_KEY(서버와 같은 값)를 저장해야 학습 기록을 풀 수 있습니다." };
  const key = await learningKey(secret);
  const patterns = [], feedback = [];
  let unreadable = 0;
  // 목록마다 (때, 번호) 커서를 따로 둔다. 같은 밀리초의 줄이 페이지 경계에 걸려도 건너뛰지 않는다. 옛 상태(since만)는 그 때 다음부터.
  const cursor = {
    events: cursors?.events ?? { at: since, id: "~" },
    feedback: cursors?.feedback ?? { at: since, seq: Number.MAX_SAFE_INTEGER },
  };
  const open = { events: true, feedback: true };
  for (let page = 0; page < NIGHTLY_LIMITS.pages && (open.events || open.feedback); page++) {
    const query = new URLSearchParams({ limit: String(NIGHTLY_LIMITS.perPage),
      eventsAfter: `${cursor.events.at}:${cursor.events.id}`, feedbackAfter: `${cursor.feedback.at}:${cursor.feedback.seq}` });
    const got = await adminCall(config, store, `/ai/admin/learning?${query}`, {}, fetcher);
    if (!got.ok) return got;
    const { events = [], feedback: notes = [] } = got.data ?? {};
    if (open.events) {
      for (const event of events) {
        const pattern = await openEvent(key, event);
        if (pattern) patterns.push(pattern); else unreadable++;
      }
      if (events.length) cursor.events = { at: events.at(-1).created_at, id: events.at(-1).id };
      open.events = events.length >= NIGHTLY_LIMITS.perPage;
    }
    if (open.feedback) {
      for (const note of notes) {
        const opened = await openNote(key, note);
        if (opened) feedback.push(opened); else unreadable++;
      }
      if (notes.length) cursor.feedback = { at: notes.at(-1).created_at, seq: notes.at(-1).seq };
      open.feedback = notes.length >= NIGHTLY_LIMITS.perPage;
    }
  }
  const nextSince = Math.min(cursor.events.at, cursor.feedback.at);
  const summary = aggregate(patterns, feedback);
  log(`학습 기록 ${summary.events}건(풀지 못함 ${unreadable}), 오답 노트 ${summary.corrections}건, 가게 이름 ${summary.merchants.length}개`);
  const worth = summary.merchants.filter((m) => m.hits >= NIGHTLY_LIMITS.minHits).slice(0, NIGHTLY_LIMITS.promptItems);
  let candidates = [];
  if (worth.length) {
    try { candidates = cleanCandidates(await runner(JSON.stringify({ merchants: worth, categories: CATEGORIES }))); }
    catch (error) { return { ok: false, reason: "claude_failed", message: error.code === "ENOENT" ? "이 맥에서 claude 명령을 찾지 못했습니다." : `claude 분석이 실패했습니다(${error.killed ? "시간 초과" : error.message}).` }; }
  }
  log(`규칙 후보 ${candidates.length}개${dryRun ? "(시험 실행: 올리지 않음)" : ""}`);
  // 규칙 적중 수: 서버에 있는 규칙과 새 후보의 패턴이 이 밤 가게 이름에 몇 번 들었는지(오답 노트는 3배).
  const listed = await adminCall(config, store, "/ai/admin/rules", {}, fetcher);
  const rulePatterns = new Set([...(listed.ok ? listed.data?.rules ?? [] : []).map((r) => r.pattern), ...candidates.map((c) => c.pattern)].filter((p) => typeof p === "string" && p));
  const hits = ruleHits([...rulePatterns], summary.merchants);
  let uploaded = null;
  if (!dryRun && (candidates.length || hits.length)) {
    const posted = await adminCall(config, store, "/ai/admin/rules", { method: "POST", body: { rules: candidates, hits } }, fetcher);
    if (!posted.ok) return posted;
    uploaded = posted.data;
  }
  const utterances = utterancePatterns(patterns, feedback);
  log(`처리 못 한 말 꼴 ${utterances.groups.length}개 · 프롬프트 후보 ${utterances.prompts.length}개(보고만)`);
  return { ok: true, since: nextSince, cursors: cursor, hits, unreadable, summary: { ...summary, merchants: summary.merchants.slice(0, 30) }, candidates, uploaded, utterances, dryRun };
}
