// AIG1122A01 Step 2: 서버 AI 단일 관문 `POST /ai/command`(설계서 1·2·9·12절 B).
//   1) 쿼터 확인(Step 1) → 넘으면 429 quota_exceeded + fallback:on_device
//   2) 문맥 조립: 앱이 보낸 정한 칸만(오늘·시간대·지금 있는 장소 이름·최근 3시간 활동·오늘 일정·최근 메모·직전 대화 2~3턴)
//      대표 결정 2026-11-22: 위치는 장소 이름만 보낸다. 좌표 칸은 이름이 무엇이든 받지 않고, 글 속 좌표·카드·주민번호는 지운다(AGENTS.md 3절).
//   3) AI 두뇌: Bedrock → Azure(ai-models.js). 장소 도구는 Algolia → TourAPI → 카카오(서버 전체 하루 30건 하드 캡) 순서
//   4) 확신도 3단계: 확신이 높고 하나만 바꾸면 auto, 모호하거나 여러 개·여행 가안이면 confirm(앱이 [확인]/[수정] 칩)
//   5) 성공한 응답만 쿼터에서 1회 차감. 실패는 차감하지 않는다. 같은 reqId는 한 번만 처리한다(ai_tasks).
// 반영은 하지 않는다. 앱이 결과를 보고(또는 auto면 바로) 스스로 반영한다.
import { BUILT_IN_AGENT, chargeQuota, claimTask, createTask, ensureUser, finishTask, isId, quotaExceeded, quotaView, readConfig, reopenTask, validTimeZone } from "./ai-core.js";
import { callModel, providers } from "./ai-models.js";
import { commandPattern, recordLearningEvent } from "./ai-learning.js";
import { searchConfig, INDEX_NAME } from "./algolia.js";
import { readContext, redact, shapeCommand, shapeTrip, CONVERSE_ACTIONS } from "./assist.js";
import { EXPENSE_CATEGORIES, TRIP_STATUSES } from "./validate.js";
import { json, tooMany } from "./http.js";
import { userState } from "./state.js";

export const COMMAND_LIMITS = {
  textChars: 1000,
  turns: 3,
  turnChars: 500,
  recent: 12,
  schedule: 10,
  memos: 5,
  memoChars: 200,
  nameChars: 60,
  maxTokens: 1500,
  toolRounds: 2,
  placeResults: 5,
  kakaoGlobalDaily: 30,
  globalCallsPerDay: 500,
  commands: 10,
  autoConfidence: 0.85,
};
export const INTENTS = ["record", "edit", "search", "plan_trip", "question", "other"];

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const TIME = /^([01]\d|2[0-3]):[0-5]\d$/;
const STAMP = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2})?([+-]\d{2}:\d{2}|Z)$/;
const CODE = /^[a-z][A-Za-z0-9_-]{0,31}$/;

// MARK: 요청 읽기

/** 짧은 글 하나: 다듬고 민감정보를 지운다. 무엇을 지웠는지 found에 센다. */
function cleanText(value, max, found) {
  if (typeof value !== "string" || !value.trim()) return undefined;
  const r = redact(value.trim().slice(0, max));
  r.found.forEach((kind) => found.add(kind));
  return r.text;
}

/** 본문 → { reqId, text, turns, context, tz, redacted } 또는 { error }. 좌표 칸은 어디에 있어도 옮기지 않는다(정한 칸만 복사). */
export function readCommand(body, limits = COMMAND_LIMITS) {
  if (body?.format !== "bokki-ai-command" || body?.version !== 1) return { error: "bad_format" };
  if (!isId(body.reqId, "req")) return { error: "bad_req_id" };
  if (typeof body.text !== "string" || !body.text.trim()) return { error: "bad_text" };
  if (body.text.length > limits.textChars) return { error: "text_too_long" };
  const found = new Set();
  const text = cleanText(body.text, limits.textChars, found);
  const turns = [];
  for (const turn of Array.isArray(body.turns) ? body.turns.slice(-limits.turns) : []) {
    if (turn?.role !== "user" && turn?.role !== "assistant") return { error: "bad_turns" };
    const t = cleanText(turn.text, limits.turnChars, found);
    if (t) turns.push({ role: turn.role, text: t });
  }
  const raw = body.context && typeof body.context === "object" ? body.context : {};
  const context = readContext(raw, found); // today·timeZone(오프셋)·language·region·trip·categories
  const place = cleanText(raw.placeName, limits.nameChars, found);
  if (place) context.placeName = place;
  const recent = (Array.isArray(raw.recent) ? raw.recent : []).slice(-limits.recent).map((item) => {
    if (!TIME.test(item?.start ?? "") || !CODE.test(item?.kind ?? "")) return null;
    const out = { start: item.start, kind: item.kind };
    if (TIME.test(item.end ?? "")) out.end = item.end;
    if (CODE.test(item.mode ?? "")) out.mode = item.mode;
    const name = cleanText(item.placeName, limits.nameChars, found);
    if (name) out.placeName = name;
    const title = cleanText(item.title, limits.nameChars, found);
    if (title) out.title = title;
    return out;
  }).filter(Boolean);
  if (recent.length) context.recent = recent;
  const schedule = (Array.isArray(raw.schedule) ? raw.schedule : []).slice(0, limits.schedule).map((item) => {
    const title = cleanText(item?.title, limits.nameChars, found);
    if (!title || !(STAMP.test(item?.start ?? "") || TIME.test(item?.start ?? ""))) return null;
    return { start: item.start, ...(STAMP.test(item.end ?? "") || TIME.test(item.end ?? "") ? { end: item.end } : {}), title };
  }).filter(Boolean);
  if (schedule.length) context.schedule = schedule;
  const memos = (Array.isArray(raw.memos) ? raw.memos : []).slice(-limits.memos).map((item) => {
    const memoText = cleanText(item?.text, limits.memoChars, found);
    return memoText ? { ...(TIME.test(item?.time ?? "") ? { time: item.time } : {}), text: memoText } : null;
  }).filter(Boolean);
  if (memos.length) context.memos = memos;
  const tz = validTimeZone(raw.tz) ? raw.tz : null;
  return { reqId: body.reqId, text, turns, context, tz, learning: body.consent?.learning === true, redacted: [...found].sort() };
}

// MARK: 프롬프트·도구

const ACTION_GUIDE = [
  "addSchedule: title, start (ISO 8601 with offset), end?, note?, categoryId? (only an id from context.categories), important?, plannedSpend? (KRW)",
  "addMemo: text (<=1000), date? (YYYY-MM-DD), time? (HH:mm)",
  "addExpense: amount (>0, number), currency? (ISO 4217, default KRW), title (<=60), category? (" + EXPENSE_CATEGORIES.join("|") + "), kind? (expense|income), date?, time?, tripId? (context.trip.id), note?",
  "addTripStop: title, date (YYYY-MM-DD), tripId? (context.trip.id), status? (" + TRIP_STATUSES.join("|") + ")",
  "addGoal: title, start (YYYY-MM-DD), end?",
  "addTrip: title (<=60), start (YYYY-MM-DD), end?, countryCode? (ISO 3166-1 alpha-2), regionName?, currency?",
];

export function commandPrompt(context) {
  return [
    "You are Bokki, the built-in assistant of the BOKKI Plan iOS app (day log, ledger, schedule, travel). The user spoke or typed one short request; it may come from on-device speech recognition and contain typos, spoken numbers (이천 원 = 2000) or pronouns (아까 거기 = the place in context.recent or context.placeName).",
    "Resolve the request using the context: placeName is where the user is now (a name only), recent is the last 3 hours of activities/moves, schedule is today's plan, memos are recent notes, and the earlier turns are the last mini-chat lines.",
    "Finish by calling bokki_reply exactly once. Reply in the user's language (Korean unless context.language is en), in one or two short sentences.",
    "Set intent, and confidence between 0 and 1 for how sure you are about what to change and its date, place and amount. If a date, place or amount is ambiguous, set needsConfirm true and write confirmText as one short question that states your interpretation (e.g. \"동아웰빙타운 주차장 2,000원 등록할까요?\").",
    "Never guess an amount or a date that is not stated or clearly implied. Never output coordinates, card numbers or ID numbers; places are names only. [위치 생략] marks removed private data; do not ask for it.",
    "You may call search_places (at most twice) only when a place name must be found or checked. It returns names and addresses, never coordinates.",
    "For a multi-day trip request, return trip as a draft bokki-trip { title, startDate, endDate, items: [{ id, type (flight|lodging|activity|meal|transport|other), title, start (ISO 8601 with offset), end?, place?: { name, address? } }] }. Unconfirmed flights get titles like \"[가안] 김포 → 도쿄\" with plausible times matching the request (e.g. early morning out, evening back). Do not also return addTrip for the same trip.",
    "Allowed command actions and fields (adding only; edits and deletes are not available here):",
    ...ACTION_GUIDE.map((line) => "- " + line),
    "Context: " + JSON.stringify(context),
  ].join("\n");
}

// Nova는 스키마에 적힌 칸만 낼 수 있다(제약 디코딩). 적히지 않은 칸을 쓰려 하면 424 ModelErrorException이 난다.
// 그래서 ACTION_GUIDE의 칸을 모두 적는다. 동작별로 쓰지 않는 칸은 비워 두고, 걸러 내기는 shapeCommand가 한다.
const STR = { type: "string" };
const COMMAND_ITEM_SCHEMA = {
  type: "object",
  required: ["action"],
  properties: {
    action: { type: "string", enum: CONVERSE_ACTIONS },
    title: STR, text: STR, note: STR,
    start: { type: "string", description: "ISO 8601 with offset for addSchedule; YYYY-MM-DD for addGoal and addTrip" },
    end: STR, date: { type: "string", description: "YYYY-MM-DD" }, time: { type: "string", description: "HH:mm" },
    categoryId: STR, important: { type: "boolean" }, plannedSpend: { type: "number" },
    amount: { type: "number" }, currency: STR, category: { type: "string", enum: EXPENSE_CATEGORIES }, kind: { type: "string", enum: ["expense", "income"] },
    tripId: STR, status: { type: "string", enum: TRIP_STATUSES },
    countryCode: STR, regionName: STR,
  },
};
const TRIP_DRAFT_SCHEMA = {
  type: "object",
  description: "Draft bokki-trip for a multi-day plan.",
  required: ["title", "startDate", "endDate", "items"],
  properties: {
    title: STR, startDate: STR, endDate: STR,
    items: {
      type: "array",
      items: {
        type: "object",
        required: ["id", "type", "title", "start"],
        properties: {
          id: STR, type: { type: "string", enum: ["flight", "lodging", "activity", "meal", "transport", "other"] }, title: STR, start: STR, end: STR,
          place: { type: "object", required: ["name"], properties: { name: STR, address: STR } },
        },
      },
    },
  },
};

export const TOOLS = [
  {
    name: "bokki_reply",
    description: "The final answer: message to the user, interpretation, confidence and the app actions to propose.",
    schema: {
      type: "object",
      required: ["reply", "intent", "confidence"],
      properties: {
        reply: { type: "string" },
        intent: { type: "string", enum: INTENTS },
        confidence: { type: "number", minimum: 0, maximum: 1 },
        needsConfirm: { type: "boolean" },
        confirmText: { type: "string" },
        commands: { type: "array", items: COMMAND_ITEM_SCHEMA },
        trip: TRIP_DRAFT_SCHEMA,
      },
    },
  },
  {
    name: "search_places",
    description: "Find places by name or keyword. Returns up to 5 names with area/address and category. No coordinates.",
    schema: {
      type: "object",
      required: ["query"],
      properties: { query: { type: "string", description: "Place name or keyword, e.g. 신주쿠 쇼핑" }, area: { type: "string", description: "City or district, optional" } },
    },
  },
];

// MARK: 장소 도구(Algolia → TourAPI → 카카오)

const short = (value, max) => (typeof value === "string" && value.trim() ? value.trim().slice(0, max) : undefined);
const place = (name, address, category) => Object.fromEntries(Object.entries({ name: short(name, 80), address: short(address, 120), category: short(category, 40) }).filter(([, v]) => v));

async function fromAlgolia(env, query, fetcher) {
  const config = searchConfig(env);
  if (!config) return null;
  try {
    const response = await fetcher(`https://${config.appId}-dsn.algolia.net/1/indexes/${encodeURIComponent(INDEX_NAME)}/query`, {
      method: "POST", headers: { "x-algolia-application-id": config.appId, "x-algolia-api-key": config.key, "content-type": "application/json" },
      body: JSON.stringify({ query, hitsPerPage: COMMAND_LIMITS.placeResults, attributesToRetrieve: ["name", "nameKo", "area", "category"] }),
    });
    if (!response.ok) return null;
    const hits = (await response.json())?.hits;
    return (Array.isArray(hits) ? hits : []).map((h) => place(h?.nameKo || h?.name, h?.area, h?.category)).filter((p) => p.name);
  } catch { return null; }
}

async function fromTour(env, query, fetcher) {
  const key = env.TOUR_API_KEY;
  if (!key) return null;
  const target = new URL("https://apis.data.go.kr/B551011/KorService2/searchKeyword2");
  for (const [name, value] of [["serviceKey", key], ["MobileOS", "IOS"], ["MobileApp", "BOKKIPlan"], ["_type", "json"], ["numOfRows", String(COMMAND_LIMITS.placeResults)], ["pageNo", "1"], ["keyword", query]]) target.searchParams.set(name, value);
  try {
    const response = await fetcher(target);
    if (!response.ok) return null;
    const items = (await response.json())?.response?.body?.items?.item;
    return (Array.isArray(items) ? items : []).map((i) => place(i?.title, i?.addr1, "tour")).filter((p) => p.name);
  } catch { return null; }
}

async function fromKakao(env, query, fetcher) {
  if (!env.KAKAO_REST_API_KEY) return null;
  // 최후 보루: 서버 전체 하루 30건.
  const budget = await userState(env, "global:ai-places-kakao").call("countDaily", { name: "ai-places-kakao", limit: COMMAND_LIMITS.kakaoGlobalDaily, now: env.NOW?.() ?? Date.now() });
  if (!budget.ok) return null;
  const target = new URL("https://dapi.kakao.com/v2/local/search/keyword.json");
  target.searchParams.set("query", query);
  target.searchParams.set("size", String(COMMAND_LIMITS.placeResults));
  try {
    const response = await fetcher(target, { headers: { authorization: `KakaoAK ${env.KAKAO_REST_API_KEY}` } });
    if (!response.ok) return null;
    const docs = (await response.json())?.documents;
    return (Array.isArray(docs) ? docs : []).map((d) => place(d?.place_name, d?.road_address_name || d?.address_name, d?.category_group_name)).filter((p) => p.name);
  } catch { return null; }
}

/** 장소 찾기. 앞 공급자가 비었거나 꺼져 있으면 다음으로. 좌표는 어느 공급자에서도 돌려주지 않는다. */
export async function searchPlaces(env, input, fetcher = env.FETCH ?? fetch) {
  const query = [short(input?.query, 60), short(input?.area, 40)].filter(Boolean).join(" ");
  if (!query) return { source: null, places: [] };
  const redacted = redact(query).text;
  for (const [source, run] of [["algolia", fromAlgolia], ["tourapi", fromTour], ["kakao", fromKakao]]) {
    const places = await run(env, redacted, fetcher);
    if (places?.length) return { source, places: places.slice(0, COMMAND_LIMITS.placeResults) };
  }
  return { source: null, places: [] };
}

// MARK: 응답 다듬기

/** bokki_reply 입력 → 앱에 줄 결과. 확신도로 auto/confirm을 정한다(12절 B 3단계). */
export function shapeResult(input, limits = COMMAND_LIMITS) {
  const reply = redact(typeof input?.reply === "string" ? input.reply : "").text.slice(0, 1000);
  const intent = INTENTS.includes(input?.intent) ? input.intent : "other";
  const confidence = Number.isFinite(input?.confidence) ? Math.min(1, Math.max(0, input.confidence)) : 0;
  const raw = Array.isArray(input?.commands) ? input.commands.slice(0, limits.commands) : [];
  const commands = raw.map(shapeCommand).filter(Boolean);
  const trip = input?.trip ? shapeTrip(input.trip) : null;
  const draft = trip ? { is_draft: true, trip: { ...trip, is_draft: true, items: trip.items.map((item) => ({ ...item, is_draft: true })) } } : null;
  const confirmText = short(input?.confirmText, 200);
  const changes = commands.length + (draft ? 1 : 0);
  const confirm = Boolean(draft) || input?.needsConfirm === true || confidence < limits.autoConfidence || commands.length > 1;
  return {
    reply, intent, confidence: Math.round(confidence * 100) / 100,
    execution: changes === 0 ? "none" : confirm ? "confirm" : "auto",
    ...(changes && confirm ? { confirmText: confirmText ? redact(confirmText).text : reply } : {}),
    commands, ...(draft ? { draft } : {}),
    dropped: raw.length - commands.length + (input?.trip && !trip ? 1 : 0),
  };
}

// MARK: 경로

const fail = (status, error, extra = {}) => json({ error, fallback: "on_device", ...extra }, status);

/** POST /ai/command (주인 키). */
export async function commandRoute(ctx, body) {
  const db = ctx.env.RELAY_DB;
  if (!db) return fail(503, "unavailable");
  const parsed = readCommand(body);
  if (parsed.error) return json({ error: parsed.error }, 400);
  const list = providers(ctx.env);
  if (!list.length) return fail(503, "ai_unavailable");
  const now = ctx.now;

  const user = await ensureUser(db, ctx.master, now, parsed.tz);
  const config = await readConfig(db);
  const before = quotaView(user, config, now);
  if (before.remaining === 0) return quotaExceeded(before);

  const task = await createTask(db, { userId: user.user_id, taskType: "command", reqId: parsed.reqId, hasExternal: false, config, now });
  if (task.error) return json({ error: task.error }, 400);
  if (!task.created) {
    // 같은 reqId 재시도(앱의 오프라인 큐): 끝나지 못한 내 작업은 다시 맡는다. 실패한 것은 다시 열고,
    // 대기 중이거나 선점이 만료된 것은 아래 claimTask가 맡는다. 이미 끝난 것과 남의 작업만 409.
    const row = await db.prepare("SELECT user_id, status FROM ai_tasks WHERE req_id = ?").bind(parsed.reqId).first();
    if (!row || row.user_id !== user.user_id || row.status === "done") {
      return json({ error: "duplicate_request", reqId: parsed.reqId, status: row?.user_id === user.user_id ? row.status : null }, 409);
    }
    if (row.status === "failed") await reopenTask(db, { reqId: parsed.reqId, userId: user.user_id, now });
  }
  const claim = await claimTask(db, { reqId: parsed.reqId, agtId: BUILT_IN_AGENT, source: "built_in_ai", now, leaseMs: config.claim_lease_minutes * 60_000 });
  if (!claim.claimed) return json({ error: "duplicate_request", reqId: parsed.reqId, status: claim.error === "already_finished" ? "done" : "in_progress" }, 409);
  const close = (status) => finishTask(db, { reqId: parsed.reqId, agtId: BUILT_IN_AGENT, version: claim.version, status, now });

  const global = await userState(ctx.env, "global:ai-command").call("countDaily", { name: "ai-command", limit: Number(ctx.env.AI_COMMAND_GLOBAL_DAILY) > 0 ? Number(ctx.env.AI_COMMAND_GLOBAL_DAILY) : COMMAND_LIMITS.globalCallsPerDay, now });
  if (!global.ok) { await close("failed"); return tooMany("daily_ai_server_limit", global.retryAfter, { fallback: "on_device" }); }

  const messages = [...parsed.turns.map((t) => ({ role: t.role, text: t.text })), { role: "user", text: parsed.text }];
  while (messages.length && messages[0].role !== "user") messages.shift();
  const usage = { inputTokens: 0, outputTokens: 0 };
  const searched = [];
  let provider = null, final = null;
  for (let round = 0; round <= COMMAND_LIMITS.toolRounds; round++) {
    const result = await callModel(list, { system: commandPrompt(parsed.context), messages, tools: round < COMMAND_LIMITS.toolRounds ? TOOLS : TOOLS.slice(0, 1), maxTokens: COMMAND_LIMITS.maxTokens, temperature: 0.2 }, { fetcher: ctx.env.FETCH ?? fetch, now });
    if (!result.ok) {
      // 진단용 한 줄(실시간 tail에서만 보임): 오류 이름·상류 상태만. 키·대화·상류 본문은 남기지 않는다.
      console.warn(JSON.stringify({ ai: "command_failed", round, error: result.error, upstreamStatus: result.upstreamStatus, upstreamType: result.upstreamType }));
      await close("failed");
      return result.status === 429 ? tooMany(result.error, 30, { fallback: "on_device" }) : fail(result.status, result.error);
    }
    provider = result.provider;
    usage.inputTokens += result.usage.inputTokens;
    usage.outputTokens += result.usage.outputTokens;
    final = result.toolCalls.find((c) => c.name === "bokki_reply") ?? null;
    if (final) break;
    const searches = result.toolCalls.filter((c) => c.name === "search_places").slice(0, 2);
    if (!searches.length) {
      console.warn(JSON.stringify({ ai: "command_no_reply", round, provider, stopReason: result.stopReason, tools: result.toolCalls.map((c) => c.name).slice(0, 4), textChars: result.text.length }));
      break;
    }
    const results = [];
    for (const call of searches) {
      const found = await searchPlaces(ctx.env, call.input);
      if (found.source) searched.push(found.source);
      results.push({ id: call.id, output: { source: found.source ?? "none", places: found.places } });
    }
    messages.push({ role: "assistant", toolCalls: searches }, { role: "tool", results });
  }
  if (!final) { await close("failed"); return fail(502, "ai_no_reply"); }

  const shaped = shapeResult(final.input, { ...COMMAND_LIMITS, autoConfidence: config.auto_confidence });
  // Step 5: 학습 동의가 있으면 비식별 패턴만 봉인해 남긴다. 실패해도 답은 돌려준다.
  if (parsed.learning) {
    try {
      await recordLearningEvent(ctx.env, { id: parsed.reqId, userId: user.user_id, agtId: BUILT_IN_AGENT, source: "built_in_ai", taskType: "command", pattern: commandPattern(parsed, shaped), now });
    } catch { /* 학습 기록은 답보다 덜 중요하다 */ }
  }
  await chargeQuota(db, user, config, now); // 성공한 응답만 센다. 경합으로 막혀도 이미 한 일은 돌려준다.
  await close("done");
  const fresh = await db.prepare("SELECT * FROM user_ai_quotas WHERE user_id = ?").bind(user.user_id).first();
  return json({
    format: "bokki-ai-command-result", version: 1, reqId: parsed.reqId, source: "built_in_ai", agtId: BUILT_IN_AGENT,
    ...shaped, ...(searched.length ? { placeSources: [...new Set(searched)] } : {}),
    redacted: parsed.redacted, provider, usage, quota: quotaView(fresh ?? user, config, now),
  }, 200);
}
