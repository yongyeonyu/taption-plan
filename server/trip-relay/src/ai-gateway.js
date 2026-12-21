// AIG1122A01 Step 2: 서버 AI 단일 관문 `POST /ai/command`(설계서 1·2·9·12절 B).
//   1) 관문(ai-gate.js, QTA1124A01): 체험 종료 403 · 월 예산 503 · 주/평생 한도 429 · 분당 6회/동시 1건 429. 모두 fallback:on_device
//   2) 문맥 조립: 앱이 보낸 정한 칸만(오늘·시간대·지금 있는 장소 이름·오늘 0시부터 활동 30개·오늘 일정·최근 메모·오늘/어제 요약·직전 대화 2~3턴)
//      기록 질문(RQY1123A01, 브리지 20261123-1822): AI는 search.record 조건만 만들고, 기기가 찾은 숫자·최대 10건을 recordResult로 실어
//      다시 보내면(followUp = 1차 reqId) 그 값만으로 답한다. 2차는 쿼터를 깎지 않는다.
//      대표 결정 2026-11-22: 위치는 장소 이름만 보낸다. 좌표 칸은 이름이 무엇이든 받지 않고, 글 속 좌표·카드·주민번호는 지운다(AGENTS.md 3절).
//   3) AI 두뇌: Bedrock → Azure(ai-models.js). 장소 도구는 Algolia → TourAPI → 카카오(서버 전체 하루 30건 하드 캡) 순서
//   4) 확신도 3단계: 확신이 높고 하나만 바꾸면 auto, 모호하거나 여러 개·여행 가안이면 confirm(앱이 [확인]/[수정] 칩)
//   5) 성공한 응답만 쿼터에서 1회 차감. 실패는 차감하지 않는다. 같은 reqId는 한 번만 처리한다(ai_tasks).
// 반영은 하지 않는다. 앱이 결과를 보고(또는 auto면 바로) 스스로 반영한다.
import { BUILT_IN_AGENT, SAVER_LIMITS, claimTask, createTask, finishTask, isId, reopenTask, routeReason, validTimeZone } from "./ai-core.js";
import { openGate, settleFailure, settleSuccess } from "./ai-gate.js";
import { callModel, providers, usableProviders } from "./ai-models.js";
import { tourKey } from "./ai-ping.js";
import { commandPattern, recordLearningEvent } from "./ai-learning.js";
import { searchConfig, validCity, INDEX_NAME } from "./algolia.js";
import { counterLimit } from "./api-limits.js";
import { dataBlock, readContext, redact, shapeCommand, shapeTrip, CONVERSE_ACTIONS, COMMAND_ITEM_SCHEMA, TRIP_DRAFT_SCHEMA } from "./assist.js";
import { EXPENSE_CATEGORIES, SCHEDULE_TARGETS, TRIP_STATUSES } from "./validate.js";
import { json, tooMany } from "./http.js";
import { openJson, sealJson, sha256Hex } from "./crypto.js";
import { userState } from "./state.js";
import { readActivity } from "./store.js";
import { AGENT_GUIDE, AGENT_LIMITS, AGENT_TOOLS, SESSION_ID, agentEligible, agentToolbox, closeSession, openSession } from "./agent-core.js";

export const COMMAND_LIMITS = {
  textChars: 1000,
  turns: 3,
  turnChars: 500,
  recent: 30,
  recordItems: 10,
  summaryCategories: 12,
  followUpMinutes: 10,
  schedule: 10,
  memos: 5,
  memoChars: 200,
  nameChars: 60,
  maxTokens: 1500,
  toolRounds: 2,
  placeResults: 5,
  weatherHours: 6,
  kakaoGlobalDaily: 30,
  globalCallsPerDay: 500,
  commands: 10,
  autoConfidence: 0.85,
  replyKeepMs: 10 * 60_000, // 끝낸 답을 봉인해 두는 시간(끊긴 요청 다시 받기)
  deadlineMs: 28_000, // 앱은 35초만 기다린다. 모델·장소 찾기를 모두 이 안에 끝낸다.
};
/** 명령 없이 「메모를 남길까요?」만 물은 답. 앱에 확인 단추가 생기도록 메모 명령을 붙인다. */
const ASKS_MEMO = /메모(를|로)?\s*(남길까|남겨\s?(둘|드릴|놓을)까|저장할까|저장해\s?(둘|드릴)까|적어\s?(둘|놓을|드릴)까)|\b(save|add|leave|make)\b (it |this |that )?(as )?a memo\b[^?]{0,20}\?/i;
/** 메모 말고 다른 곳에 넣을지도 함께 묻는 말. 확인 단추가 뜻과 어긋날 수 있어 붙이지 않는다. */
const ASKS_OTHER = /(일정|지출|수입|가계부)[^?？]{0,15}까|아니면|instead|\b(schedule|expense|calendar)\b/i;
/** 앞 질문에 대한 짧은 대답은 메모 본문이 아니다. */
// RVQ1208A01: 「내가 BMW 매장에 언제 갔지」처럼 내가 다녀온 때를 묻는 말. 모델이 「매장」에 끌려 places로 보내도 기록 찾기로 돌린다.
const PAST_VISIT = /(언제|며칠|몇\s?번|마지막으로).{0,12}(갔|가봤|가 봤|다녀|들렀|방문)|(갔던|다녀온|가 본|가본|들렀던)\s?(적|날|때)|(간|갔던|다녀온|들른)\s?(게|건|거|날|때)\s?(언제|며칠)|\bwhen did (i|we) (go|visit|last go)\b|\bhave i (been|gone) to\b/i;
// 기록 제목에 잘 안 들어가는 덧말. 「BMW 매장」 → 「BMW」로 찾아야 「BMW 드라이빙 센터」 같은 기록에 걸린다.
const VISIT_FILLER = /\s*(매장|가게|지점|점포|쪽|거기|그곳|store|shop)\s*$/i;
const ANSWER_ONLY = /^(응|어|네|예|그래|좋아|아니|아니요|ㅇㅇ|yes|ok|okay|no|sure)[.!~ ]*$/i;
export const INTENTS = ["record", "edit", "search", "plan_trip", "question", "other"];
/** 확인 없이(auto) 앱이 바로 반영해도 되는 동작: 새로 더하기만. 고치기·지우기·덮어쓰기는 넣지 않는다(SEC1124A01). */
export const AUTO_ACTIONS = ["addSchedule", "addMemo", "addExpense", "addTripStop", "addGoal", "addTrip"];

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const TIME = /^([01]\d|2[0-3]):[0-5]\d$/;
const STAMP = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2})?([+-]\d{2}:\d{2}|Z)$/;
const CODE = /^[a-z][A-Za-z0-9_-]{0,31}$/;
const CATEGORY = /^[A-Za-z0-9_-]{1,30}$/;
const RECORD_ID = /^[A-Za-z0-9_.-]{1,60}$/;

// 기록 질문 조건(앱 AssistantRecordQuery와 같은 칸).
export const RECORD_KINDS = ["activity", "ledger", "memos", "schedule", "trips", "weather"];
export const RECORD_METRICS = ["minutes", "steps", "distance", "sleepMinutes", "driveDistance", "amount", "count"];
export const RECORD_AGGREGATIONS = ["list", "sum", "max", "min", "avg", "count", "dday"];
export const RECORD_RELATIVE = ["today", "yesterday", "this_week", "last_week", "this_month", "last_month", "last_7d", "last_30d", "next_7d", "next_30d", "this_year", "all"];
const RESULT_UNITS = ["minutes", "steps", "meters", "KRW", "days", "count", "celsius"];

// MARK: 요청 읽기

/** 짧은 글 하나: 다듬고 민감정보를 지운다. 무엇을 지웠는지 found에 센다. */
function cleanText(value, max, found) {
  if (typeof value !== "string" || !value.trim()) return undefined;
  const r = redact(value.trim().slice(0, max));
  r.found.forEach((kind) => found.add(kind));
  return r.text;
}

const temp = (value) => (Number.isFinite(value) && value >= -80 && value <= 70 ? Math.round(value * 10) / 10 : undefined);
const chance = (value) => (Number.isFinite(value) && value >= 0 && value <= 1 ? Math.round(value * 100) / 100 : undefined);
const compact = (object) => Object.fromEntries(Object.entries(object).filter(([, v]) => v !== undefined));

/** 앱이 가진 날씨 요약(좌표 없음). 기온은 섭씨, 강수확률은 0~1. 모양이 틀린 칸은 버린다. */
export function readWeather(raw, found = new Set(), limits = COMMAND_LIMITS) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return undefined;
  const condition = cleanText(raw.condition, 30, found);
  const out = compact({
    tempC: temp(raw.tempC), feelsLikeC: temp(raw.feelsLikeC), condition, minC: temp(raw.minC), maxC: temp(raw.maxC),
    precipChance: chance(raw.precipChance), placeName: cleanText(raw.placeName, limits.nameChars, found),
    observedAt: TIME.test(raw.observedAt ?? "") ? raw.observedAt : undefined,
  });
  const hourly = (Array.isArray(raw.hourlySummary) ? raw.hourlySummary : []).slice(0, limits.weatherHours).map((h) => {
    if (!TIME.test(h?.time ?? "")) return null;
    const row = compact({ time: h.time, tempC: temp(h.tempC), condition: cleanText(h.condition, 30, found), precipChance: chance(h.precipChance) });
    return Object.keys(row).length > 1 ? row : null;
  }).filter(Boolean);
  if (hourly.length) out.hourlySummary = hourly;
  return Object.keys(out).length ? out : undefined;
}

const whole = (value, max) => (Number.isInteger(value) && value >= 0 && value <= max ? value : undefined);
const finite = (value) => (Number.isFinite(value) && Math.abs(value) < 1e12 ? Math.round(value * 10) / 10 : undefined);

/** 오늘·어제 요약(브리지 20261123-1810): 숫자와 대분류 이름만. */
export function readSummary(raw, found = new Set(), limits = COMMAND_LIMITS) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return undefined;
  const out = compact({
    steps: whole(raw.steps, 1_000_000), incomeKRW: whole(raw.incomeKRW, 1e9), expenseKRW: whole(raw.expenseKRW, 1e9),
    sleepMinutes: whole(raw.sleepMinutes, 1_440),
  });
  const categories = (Array.isArray(raw.categories) ? raw.categories : []).slice(0, limits.summaryCategories).map((c) => {
    const title = cleanText(c?.title, 30, found);
    const minutes = whole(c?.minutes, 1_440);
    return title && minutes && RECORD_ID.test(c?.id ?? "") ? { id: c.id, title, minutes } : null;
  }).filter(Boolean);
  if (categories.length) out.categories = categories;
  return Object.keys(out).length ? out : undefined;
}

/** 기기가 찾은 기록 결과. 모양이 틀리면 { error }(422 bad_record_query). 좌표·주소 칸은 옮기지 않는다. */
export function readRecordResult(raw, found = new Set(), limits = COMMAND_LIMITS) {
  if (raw === undefined || raw === null) return {};
  if (typeof raw !== "object" || Array.isArray(raw) || !RECORD_KINDS.includes(raw.kind) || !RECORD_AGGREGATIONS.includes(raw.aggregation)
      || !Number.isInteger(raw.total) || raw.total < 0) return { error: "bad_record_query" };
  if (raw.unit !== undefined && !RESULT_UNITS.includes(raw.unit)) return { error: "bad_record_query" };
  if (!Array.isArray(raw.items ?? []) || (raw.items ?? []).length > limits.recordItems) return { error: "bad_record_query" };
  const items = [];
  for (const item of raw.items ?? []) {
    const title = cleanText(item?.title, 80, found);
    if (!DATE.test(item?.date ?? "") || !title) return { error: "bad_record_query" };
    items.push(compact({
      date: item.date, time: TIME.test(item.time ?? "") ? item.time : undefined, title,
      place: cleanText(item.place, limits.nameChars, found), amountKRW: finite(item.amountKRW), value: finite(item.value),
    }));
  }
  return {
    value: compact({
      kind: raw.kind, aggregation: raw.aggregation, total: raw.total,
      from: DATE.test(raw.from ?? "") ? raw.from : undefined, to: DATE.test(raw.to ?? "") ? raw.to : undefined,
      value: finite(raw.value), unit: raw.unit, note: CODE.test(raw.note ?? "") ? raw.note : undefined, items,
    }),
  };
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
  const weather = readWeather(raw.weather, found);
  if (weather) context.weather = weather;
  const today = readSummary(raw.todaySummary, found);
  if (today) context.todaySummary = today;
  const yesterday = readSummary(raw.yesterdaySummary, found);
  if (yesterday) context.yesterdaySummary = yesterday;
  const record = readRecordResult(raw.recordResult, found);
  if (record.error) return { error: record.error };
  if (record.value) context.recordResult = record.value;
  let followUp = null;
  if (body.followUp !== undefined) {
    if (!isId(body.followUp, "req") || body.followUp === body.reqId || !record.value) return { error: "bad_follow_up" };
    followUp = body.followUp;
  }
  const tz = validTimeZone(raw.tz) ? raw.tz : null;
  // AGT1208A01: 세션을 이어 갈 때만 싣는다. 없으면 새 세션(옛 앱은 보내지 않는다).
  if (body.sessionId !== undefined && !SESSION_ID.test(body.sessionId ?? "")) return { error: "bad_session_id" };
  // QTA1124A01 5-3: 앱이 서버로 보낸 사유(route.reason). 모양이 틀려도 거절하지 않고 other로 센다(옛 앱은 보내지 않는다).
  const route = body.route && typeof body.route === "object" && body.route.decided === "server" ? { reason: body.route.reason } : null;
  return { reqId: body.reqId, text, turns, context, tz, followUp, route, sessionId: body.sessionId ?? null, learning: body.consent?.learning === true, redacted: [...found].sort() };
}

// MARK: 프롬프트·도구

const sumMinutes = (summary) => (summary?.categories ?? []).reduce((total, c) => total + c.minutes, 0);
function dayFacts(summary) {
  if (!summary) return undefined;
  const has = (key) => Number.isFinite(summary[key]);
  return compact({
    expenseKRW: summary.expenseKRW, incomeKRW: summary.incomeKRW,
    netKRW: has("expenseKRW") || has("incomeKRW") ? (summary.incomeKRW ?? 0) - (summary.expenseKRW ?? 0) : undefined,
    steps: summary.steps, sleepMinutes: summary.sleepMinutes,
    categoryMinutes: summary.categories?.length ? sumMinutes(summary) : undefined,
  });
}

/**
 * BRK1208A01: 답이 자료로 정해지는 값(몇 건·오늘 합계·기록 없음)은 모델이 세지 않고 서버가 계산해 준다. 숫자와 참·거짓만 담는다.
 * capped가 참이면 앱이 보낸 상한까지 찼다는 뜻이라 「N건 이상」으로만 말할 수 있다.
 */
export function computedFacts(context, limits = COMMAND_LIMITS) {
  const recent = context?.recent?.length ?? 0, schedule = context?.schedule?.length ?? 0, memos = context?.memos?.length ?? 0;
  const today = dayFacts(context?.todaySummary), yesterday = dayFacts(context?.yesterdaySummary);
  return compact({
    recordsToday: recent, recordsTodayCapped: recent >= limits.recent ? true : undefined,
    scheduleToday: schedule, scheduleTodayCapped: schedule >= limits.schedule ? true : undefined,
    memos,
    hasTodayData: recent > 0 || Boolean(today && Object.keys(today).length),
    today, yesterday,
    found: context?.recordResult ? compact({ total: context.recordResult.total, value: context.recordResult.value, unit: context.recordResult.unit }) : undefined,
  });
}

const ACTION_GUIDE = [
  "addSchedule: title, start (ISO 8601 with offset), end?, note?, categoryId? (only an id from context.categories), important?, plannedSpend? (KRW), target? (" + SCHEDULE_TARGETS.join("|") + "; set only when the user explicitly asks to put it in a calendar: 구글 캘린더 → google_calendar, 애플·아이폰·iCloud 캘린더 → apple_calendar, just 캘린더 → calendar; a plain 일정 추가 has no target)",
  "addMemo: text (<=1500), date? (YYYY-MM-DD), time? (HH:mm)",
  "addExpense: amount (>0, number), currency? (ISO 4217, default KRW), title (<=60), category? (" + EXPENSE_CATEGORIES.join("|") + "), kind? (expense|income), date?, time?, tripId? (context.trip.id), note?",
  "addTripStop: title, date (YYYY-MM-DD), tripId? (context.trip.id), status? (" + TRIP_STATUSES.join("|") + ")",
  "addGoal: title, start (YYYY-MM-DD), end?",
  "addTrip: title (<=60), start (YYYY-MM-DD), end?, countryCode? (ISO 3166-1 alpha-2), regionName?, currency?",
];

/** 고정부(역할·규칙·출력 형식)가 앞, 요청마다 바뀌는 문맥이 맨 뒤다(BRK1208A01: 앞부분이 같아야 프롬프트 캐시가 맞는다). */
export function commandPrompt(context, { agent = false } = {}) {
  return [
    "You are Bokki, the built-in assistant of the BOKKI Plan iOS app (day log, ledger, schedule, travel). The user spoke or typed one short request; it may come from on-device speech recognition and contain typos, spoken numbers (이천 원 = 2000) or pronouns (아까 거기 = the place in context.recent or context.placeName).",
    "Resolve the request using the context: placeName is where the user is now (a name only), recent is today's activities, visits and moves since midnight (up to 30, moves under 5 minutes left out), todaySummary/yesterdaySummary are minutes per category, steps, sleepMinutes and incomeKRW/expenseKRW, schedule is today's plan, memos are recent notes, and the earlier turns are the last mini-chat lines.",
    "Today and yesterday questions (오늘 어디 갔어, 오늘 뭐 했어, 어제 몇 걸음, 어제 얼마 썼어) are answered directly from recent and the summaries with concrete names, times and numbers, intent question. Never say there is no record when recent or a summary has data.",
    "The last line, Server facts, holds numbers the server already computed from the same context (recordsToday, scheduleToday, memos, hasTodayData, today/yesterday totals with netKRW = income minus expense, found for a record result). For how many, today's total and whether there is any record, use those numbers exactly; never count or add them yourself. A key ending in Capped means at least that many. When hasTodayData is false, say there is no record yet today instead of guessing.",
    "Finish by calling bokki_reply exactly once. Reply in the user's language (Korean unless context.language is en), in one or two short sentences.",
    "Set intent, and confidence between 0 and 1 for how sure you are about what to change and its date, place and amount. If a date, place or amount is ambiguous, set needsConfirm true and write confirmText as one short question that states your interpretation (e.g. \"동아웰빙타운 주차장 2,000원 등록할까요?\").",
    "Never ask whether to save or add something (\"메모를 남길까요?\") without putting that command in commands and setting needsConfirm true; without a command the user has no button to accept.",
    "Never guess an amount or a date that is not stated or clearly implied. Never output coordinates, card numbers or ID numbers; places are names only. [위치 생략] marks removed private data; do not ask for it.",
    "You may call search_places (at most twice) only when a place name must be found or checked. It returns names and addresses, never coordinates.",
    "Weather: context.weather is the weather the app already shows (current tempC, condition, today's minC/maxC, precipChance 0-1, hourlySummary). When the user asks about weather, rain, umbrella, clothes or temperature, answer directly from context.weather with concrete numbers (e.g. \"지금 3도, 비 올 확률 90%예요. 우산 챙기세요\"), intent question. Never tell the user to check another weather app or service. If context.weather is missing, say the app has not loaded today's weather yet.",
    "Outside calendars: only when the user explicitly says to put a schedule in a calendar (구글 캘린더에 넣어줘, 애플 캘린더에, 캘린더에 등록해줘), set addSchedule target. The app always keeps its own schedule too and reports where it went; in confirmText or reply say which calendar (e.g. \"구글 캘린더에도 넣을까요?\"), never that it is already there.",
    "Search: when the user wants to find something, set search { scope, query, city?, category? } and intent search. scope records = the user's own records, memos, schedule and spending (the app searches them on the device; do not invent results; query is the key words only, e.g. \"병원\").",
    "Past records (before yesterday, any period, most/least/average/total, when did I go to X, how much was Y, D-day): set search scope records with record { kind (" + RECORD_KINDS.join("|") + "), metric? (" + RECORD_METRICS.join("|") + "), aggregation (" + RECORD_AGGREGATIONS.join("|") + "), from?/to? (YYYY-MM-DD) or relative? (" + RECORD_RELATIVE.join("|") + "), keyword?, categoryId? (a ledger category " + EXPENSE_CATEGORIES.join("|") + " or an id from context.categories), amount? (KRW, an exact price), income? }. Leave the range empty for all time; never limit the period yourself. Examples: 가장 많이 걸은 날 → activity steps max; 가장 적게 잔 날 → activity sleepMinutes min; 이번 달 병원비 → ledger sum this_month categoryId health; 7천원 커피 어디 → ledger list keyword 커피 amount 7000; 천안 언제 → activity list keyword 천안; 여행까지 며칠 → trips dday. The reply then only says you are looking it up.",
    "When did I go to X is always scope records, also when X is a shop, brand or chain (BMW 매장, 스타벅스); scope places is only for finding where a place is. Never say the user went to, visited or did something unless recent, a summary or context.recordResult shows it; a place that only appears in earlier turns or search results was not visited.",
    "If the user doubts or contradicts your last answer (무슨 소리야, 내가?, 아닌데, 아니 언제 갔냐고), do not repeat it: check it against the context, and if nothing there supports it, say you could not find that record and that the earlier answer was wrong.",
    "When context.recordResult is present, it is what the app found for this same question on the device: answer in one or two sentences using only its numbers, dates, titles and places (total is the full count, items at most 10, newest first; value is the sum/avg/max/min/days in unit). Do not set search again and do not add facts that are not in it. If note is today_not_sealed, say today is not counted yet.",
    "Search scopes places and trip_pack: scope places = places or shops to find on the map. scope trip_pack = places in a city guide for a trip (city is a lowercase English slug like tokyo, osaka). For places and trip_pack the server attaches results; reply briefly that you looked them up.",
    "For a multi-day trip request, return trip as a draft bokki-trip { title, startDate, endDate, items: [{ id, type (flight|lodging|activity|meal|transport|other), title, start (ISO 8601 with offset), end?, place?: { name, address? } }] }. Unconfirmed flights get titles like \"[가안] 김포 → 도쿄\" with plausible times matching the request (e.g. early morning out, evening back). Do not also return addTrip for the same trip.",
    "Allowed command actions and fields (adding only; edits and deletes are not available here):",
    ...ACTION_GUIDE.map((line) => "- " + line),
    ...(agent ? AGENT_GUIDE : []),
    "Context (the context.* fields above):",
    ...dataBlock(context), // SEC1124A01: 사용자 글은 자료 울타리 안에만
    "Server facts: " + JSON.stringify(computedFacts(context)),
  ].join("\n");
}

export const SEARCH_SCOPES = ["records", "places", "trip_pack"];
const SEARCH_SCHEMA = {
  type: "object",
  description: "Set when the user wants to find something.",
  required: ["scope", "query"],
  properties: {
    scope: { type: "string", enum: SEARCH_SCOPES },
    query: { type: "string" },
    city: { type: "string", description: "Lowercase English city slug for trip_pack, e.g. tokyo" },
    category: { type: "string" },
    record: {
      type: "object",
      description: "Only with scope records: the condition the app runs on the device over all of the user's records.",
      required: ["kind", "aggregation"],
      properties: {
        kind: { type: "string", enum: RECORD_KINDS },
        metric: { type: "string", enum: RECORD_METRICS },
        aggregation: { type: "string", enum: RECORD_AGGREGATIONS },
        from: { type: "string", description: "YYYY-MM-DD" },
        to: { type: "string", description: "YYYY-MM-DD" },
        relative: { type: "string", enum: RECORD_RELATIVE },
        keyword: { type: "string" },
        categoryId: { type: "string" },
        amount: { type: "number" },
        income: { type: "boolean" },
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
        search: SEARCH_SCHEMA,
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
const coord = (value, max) => { const n = Number(value); return Number.isFinite(n) && Math.abs(n) <= max ? Math.round(n * 1e6) / 1e6 : undefined; };
/** 장소 한 줄. 좌표(lat·lng)는 앱에 돌려줄 결과에만 쓰고, AI에게 넘길 때는 `forModel`로 뺀다. */
const place = (name, address, category, lat, lng) => {
  const out = Object.fromEntries(Object.entries({ name: short(name, 80), address: short(address, 120), category: short(category, 40) }).filter(([, v]) => v));
  const la = coord(lat, 90), ln = coord(lng, 180);
  return la !== undefined && ln !== undefined ? { ...out, lat: la, lng: ln } : out;
};
const forModel = ({ lat, lng, ...rest }) => rest;

async function fromAlgolia(env, query, fetcher, { city, category } = {}) {
  const config = searchConfig(env);
  if (!config) return null;
  const filters = [validCity(city) ? `city:${city}` : null, CATEGORY.test(category ?? "") ? `category:${category}` : null].filter(Boolean).join(" AND ");
  try {
    const response = await fetcher(`https://${config.appId}-dsn.algolia.net/1/indexes/${encodeURIComponent(INDEX_NAME)}/query`, {
      method: "POST", headers: { "x-algolia-application-id": config.appId, "x-algolia-api-key": config.key, "content-type": "application/json" },
      body: JSON.stringify({ query, hitsPerPage: COMMAND_LIMITS.placeResults, attributesToRetrieve: ["name", "nameKo", "area", "category", "lat", "lng"], ...(filters ? { filters } : {}) }),
    });
    if (!response.ok) return null;
    const hits = (await response.json())?.hits;
    return (Array.isArray(hits) ? hits : []).map((h) => place(h?.nameKo || h?.name, h?.area, h?.category, h?.lat, h?.lng)).filter((p) => p.name);
  } catch { return null; }
}

async function fromTour(env, query, fetcher) {
  // TourAPI 키가 따로 없으면 같은 공공데이터포털 키(TAGO_SERVICE_KEY)를 쓴다(AIG1123A01).
  const key = tourKey(env)?.key;
  if (!key) return null;
  const target = new URL("https://apis.data.go.kr/B551011/KorService2/searchKeyword2");
  for (const [name, value] of [["serviceKey", key], ["MobileOS", "IOS"], ["MobileApp", "BOKKIPlan"], ["_type", "json"], ["numOfRows", String(COMMAND_LIMITS.placeResults)], ["pageNo", "1"], ["keyword", query]]) target.searchParams.set(name, value);
  try {
    // API1124A01: 사진 출처 tour와 같은 서버 전체 하루 수(`global:tour`)를 센다. 다 쓰면 다음 출처(카카오)로 넘어간다.
    let budget = { ok: true };
    try { budget = await userState(env, "global:tour").call("countDaily", { name: "tour", limit: counterLimit(env, "tour") ?? Number.MAX_SAFE_INTEGER, now: env.NOW?.() ?? Date.now() }); } catch { /* 세지 못해도 찾기는 한다 */ }
    if (!budget.ok) return null;
    const response = await fetcher(target);
    if (!response.ok) return null;
    const items = (await response.json())?.response?.body?.items?.item;
    return (Array.isArray(items) ? items : []).map((i) => place(i?.title, i?.addr1, "tour", i?.mapy, i?.mapx)).filter((p) => p.name);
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
    return (Array.isArray(docs) ? docs : []).map((d) => place(d?.place_name, d?.road_address_name || d?.address_name, d?.category_group_name, d?.y, d?.x)).filter((p) => p.name);
  } catch { return null; }
}

async function findPlaces(env, query, fetcher, filters = {}) {
  const redacted = redact(query).text;
  for (const [source, run] of [["algolia", fromAlgolia], ["tourapi", fromTour], ["kakao", fromKakao]]) {
    const places = await run(env, redacted, fetcher, filters);
    if (places?.length) return { source, places: places.slice(0, COMMAND_LIMITS.placeResults) };
  }
  return { source: null, places: [] };
}

/** AI 도구용 장소 찾기. 앞 공급자가 비었거나 꺼져 있으면 다음으로. AI에게는 좌표를 넘기지 않는다. */
export async function searchPlaces(env, input, fetcher = env.FETCH ?? fetch) {
  const query = [short(input?.query, 60), short(input?.area, 40)].filter(Boolean).join(" ");
  if (!query) return { source: null, places: [] };
  const found = await findPlaces(env, query, fetcher);
  return { source: found.source, places: found.places.map(forModel) };
}

/**
 * bokki_reply의 search → 앱에 줄 검색 결과. records는 서버에 개인 원문이 없어 앱이 기기 안에서 찾는다(결과 없음).
 * places·trip_pack은 Algolia(도시·분류 필터) → TourAPI → 카카오 순으로 찾아 장소 좌표를 붙여 준다(사용자 좌표는 쓰지 않는다).
 */
export async function searchForApp(env, search, fetcher = env.FETCH ?? fetch) {
  if (!search) return undefined;
  const out = { scope: search.scope, query: search.query, ...(search.city ? { city: search.city } : {}), ...(search.category ? { category: search.category } : {}) };
  if (search.scope === "records") return search.record ? { ...out, record: search.record } : out;
  const algolia = Boolean(searchConfig(env));
  const query = search.scope === "trip_pack" && !algolia && search.city ? `${search.query} ${search.city}` : search.query;
  const found = await findPlaces(env, query, fetcher, { city: search.city, category: search.category });
  return {
    ...out, results: found.places, source: found.source ?? "none",
    // Algolia 검색 키가 서버에 없으면 도시 팩 색인을 못 쓴다. 앱이 알 수 있게 남긴다.
    ...(algolia ? {} : { notice: "algolia_not_configured" }),
  };
}

/** bokki_reply의 search 칸 다듬기. */
export function shapeSearch(raw) {
  if (!raw || typeof raw !== "object" || !SEARCH_SCOPES.includes(raw.scope)) return undefined;
  const query = short(redact(String(raw.query ?? "")).text, 60);
  if (!query) return undefined;
  const city = typeof raw.city === "string" ? raw.city.trim().toLowerCase() : "";
  const category = typeof raw.category === "string" ? raw.category.trim() : "";
  const record = raw.scope === "records" ? shapeRecordQuery(raw.record) : undefined;
  return { scope: raw.scope, query, ...(validCity(city) ? { city } : {}), ...(CATEGORY.test(category) ? { category } : {}), ...(record ? { record } : {}) };
}

/** search.record 조건 다듬기. 틀린 칸은 버리고, kind·aggregation이 틀리면 조건 전체를 버린다(앱은 query 낱말로 찾는다). */
export function shapeRecordQuery(raw) {
  if (!raw || typeof raw !== "object" || !RECORD_KINDS.includes(raw.kind)) return undefined;
  const aggregation = RECORD_AGGREGATIONS.includes(raw.aggregation) ? raw.aggregation : "list";
  const keyword = short(redact(String(raw.keyword ?? "")).text, 40);
  const amount = Number.isFinite(raw.amount) && raw.amount > 0 && raw.amount < 1e10 ? raw.amount : undefined;
  return compact({
    kind: raw.kind, aggregation,
    metric: RECORD_METRICS.includes(raw.metric) ? raw.metric : undefined,
    from: DATE.test(raw.from ?? "") ? raw.from : undefined, to: DATE.test(raw.to ?? "") ? raw.to : undefined,
    relative: RECORD_RELATIVE.includes(raw.relative) ? raw.relative : undefined,
    keyword: keyword || undefined,
    categoryId: RECORD_ID.test(raw.categoryId ?? "") ? raw.categoryId : undefined,
    amount, income: raw.income === true ? true : undefined,
  });
}

// MARK: 응답 다듬기

/** RVQ1208A01: 내가 다녀온 때를 묻는데 장소 찾기로 온 검색은 기기 기록 찾기(activity list)로 바꾼다. 앱만 내 기록을 가진다. */
export function visitAsRecords(search, userText = "") {
  // 앱이 기기 기록을 조회하기 전에는 모델의 무근거 답을 그대로 확정하지 않는다.
  if (!search) {
    const match = userText.trim().match(/^(?:(?:나|내가|나는|저|제가|저는)\s+)?([가-힣a-zA-Z]{2,24}?)(?:에는|에|으로|로)?\s*언제\s*(?:갔|다녀왔|방문했)(?:었)?(?:어|지|니|나요|냐|냐고|어요|죠|더라)?[?!.？\s]*$/u);
    if (match && !["거기","여기","어디","그때","우리","내가","나는","지난달","지난주"].includes(match[1])) {
      const keyword = match[1];
      return { scope: "records", query: keyword, record: { kind: "activity", aggregation: "list", keyword } };
    }
  }
  if (!search || search.scope !== "places" || !userText || !PAST_VISIT.test(userText)) return search;
  const keyword = search.query.replace(VISIT_FILLER, "").trim() || search.query;
  return { scope: "records", query: keyword, record: { kind: "activity", aggregation: "list", keyword } };
}

/** bokki_reply 입력 → 앱에 줄 결과. 확신도로 auto/confirm을 정한다(12절 B 3단계). */
export function shapeResult(input, limits = COMMAND_LIMITS, userText = "") {
  const reply = redact(typeof input?.reply === "string" ? input.reply : "").text.slice(0, 1000);
  const intent = INTENTS.includes(input?.intent) ? input.intent : "other";
  const confidence = Number.isFinite(input?.confidence) ? Math.min(1, Math.max(0, input.confidence)) : 0;
  let raw = Array.isArray(input?.commands) ? input.commands.slice(0, limits.commands) : [];
  const question = input?.confirmText || reply;
  const offered = Boolean(userText) && !ANSWER_ONLY.test(userText) && !raw.length && !input?.trip && !input?.search
    && ASKS_MEMO.test(question) && !ASKS_OTHER.test(question);
  if (offered) raw = [{ action: "addMemo", text: userText.slice(0, 1000) }];
  const commands = raw.map(shapeCommand).filter(Boolean);
  const trip = input?.trip ? shapeTrip(input.trip) : null;
  const draft = trip ? { is_draft: true, trip: { ...trip, is_draft: true, items: trip.items.map((item) => ({ ...item, is_draft: true })) } } : null;
  const confirmText = short(input?.confirmText, 200);
  const search = visitAsRecords(shapeSearch(input?.search), userText);
  const changes = commands.length + (draft ? 1 : 0);
  // SEC1124A01: 확신도 auto는 새로 더하기(AUTO_ACTIONS)에만. 다른 동작이 나중에 허용 목록에 들어와도 auto로 바로 반영되지 않고,
  // 모델이 고치기·지우기를 함께 냈다가 버려진 경우(dropped)에도 남은 더하기를 확인 없이 반영하지 않는다.
  const additive = commands.every((c) => AUTO_ACTIONS.includes(c.action));
  const dropped = raw.length - commands.length + (input?.trip && !trip ? 1 : 0);
  const confirm = offered || Boolean(draft) || input?.needsConfirm === true || confidence < limits.autoConfidence || commands.length > 1 || !additive || dropped > 0;
  return {
    reply, intent, confidence: Math.round(confidence * 100) / 100,
    execution: changes === 0 ? "none" : confirm ? "confirm" : "auto",
    ...(changes && confirm ? { confirmText: confirmText ? redact(confirmText).text : reply } : {}),
    commands, ...(draft ? { draft } : {}), ...(search ? { search } : {}),
    dropped,
  };
}

// MARK: 경로

const fail = (status, error, extra = {}) => json({ error, fallback: "on_device", ...extra }, status);

/**
 * POST /ai/command (주인 키). 관문(ai-gate.js, QTA1124A01 7-3) → 2차 왕복 확인 → 작업 선점 → 서버 전체 하루 상한 → 모델 → 성공 시 차감.
 * 관문에서 걸리면 모델·쿼터 카운터·ai_tasks 행이 모두 0이다. 동시 1건 락은 어떤 경우에도 finally에서 푼다.
 */
export async function commandRoute(ctx, body) {
  if (ctx.auth?.source === "mini") {
    if (body?.route?.decided !== "server" || body?.route?.reason !== "travel") return json({ error: "bad_route" }, 400);
    const { today, timeZone, language } = body.context ?? {};
    body = { format: body.format, version: body.version, reqId: body.reqId, text: body.text,
      route: { decided: "server", reason: "travel" }, context: { today, timeZone, language } };
  }
  const db = ctx.env.RELAY_DB;
  if (!db) return fail(503, "unavailable");
  const parsed = readCommand(body);
  if (parsed.error) return json({ error: parsed.error }, parsed.error === "bad_record_query" ? 422 : 400);
  const list = providers(ctx.env);
  if (!list.length) return fail(503, "ai_unavailable");
  // 이미 끝낸 요청을 다시 보낸 것이면 그 답을 그대로 준다. 모델·횟수·분당 한도를 쓰지 않는다.
  const saved = await savedReply(ctx, parsed.reqId);
  if (saved) return json(saved, 200);
  const reason = routeReason(parsed.route);
  const gate = await openGate(ctx, { db, tz: parsed.tz, reason, counted: !parsed.followUp });
  if (gate.response) return gate.response;
  const usable = usableProviders(list, gate.config);
  if (!usable.length) {
    await gate.release();
    return fail(503, "ai_unavailable");
  }
  // 앱이 먼저 끊어도 작업을 마치고 락을 푼다(waitUntil).
  const work = runCommand(ctx, db, parsed, usable, gate, reason).finally(() => gate.release());
  ctx.defer?.(work.catch(() => {}));
  return await work;
}

const replyState = async (ctx, reqId) => userState(ctx.env, `reply:${await sha256Hex(`${ctx.master}|${reqId}`)}`);
const replyAad = (ctx, reqId) => `reply|${ctx.master}|${reqId}`;

/** 10분 안에 끝낸 같은 요청의 답. 없거나 못 읽으면 null. */
async function savedReply(ctx, reqId) {
  try {
    const { sealed } = await (await replyState(ctx, reqId)).call("getReply", { now: ctx.now });
    return sealed ? await openJson(await ctx.ring.dek(), replyAad(ctx, reqId), sealed) : null;
  } catch { return null; }
}

/** 답을 사용자 키로 봉인해 잠시 둔다. 실패해도 답은 그대로 돌려준다. */
async function saveReply(ctx, reqId, body) {
  try {
    const sealed = await sealJson(await ctx.ring.dek(), replyAad(ctx, reqId), body);
    await (await replyState(ctx, reqId)).call("putReply", { sealed, expiresAt: ctx.now + COMMAND_LIMITS.replyKeepMs });
  } catch { /* 다시 받기는 덤이다 */ }
}

/** 남은 시간 안에 못 끝내면 fallback 값. */
async function within(promise, ms, fallback) {
  let timer;
  const late = new Promise((resolve) => { timer = setTimeout(() => resolve(fallback), Math.max(0, ms)); });
  try { return await Promise.race([promise, late]); } finally { clearTimeout(timer); }
}

async function runCommand(ctx, db, parsed, list, gate, reason) {
  const now = ctx.now;
  const deadline = Date.now() + (Number(ctx.env.AI_COMMAND_DEADLINE_MS) > 0 ? Number(ctx.env.AI_COMMAND_DEADLINE_MS) : COMMAND_LIMITS.deadlineMs);
  const { user, config } = gate;
  // 2차 왕복: 내 1차 질문이 끝났고 최근이며 아직 2차를 받지 않았을 때만. 1차 작업의 종류를 바꿔 한 번만 쓰게 한다(경합에도 하나만 이긴다).
  let followUp = null;
  if (parsed.followUp) {
    const since = now - COMMAND_LIMITS.followUpMinutes * 60_000;
    const taken = await db.prepare("UPDATE ai_tasks SET task_type = 'command_answered' WHERE req_id = ? AND user_id = ? AND task_type = 'command' AND status = 'done' AND updated_at >= ?")
      .bind(parsed.followUp, user.user_id, since).run();
    if ((taken?.meta?.changes ?? taken?.changes ?? 0) !== 1) return json({ error: "follow_up_unavailable", fallback: "on_device" }, 409);
    followUp = parsed.followUp;
  }
  const releaseFollowUp = async () => {
    if (followUp) await db.prepare("UPDATE ai_tasks SET task_type = 'command' WHERE req_id = ? AND user_id = ? AND task_type = 'command_answered'").bind(followUp, user.user_id).run();
  };

  const task = await createTask(db, { userId: user.user_id, taskType: followUp ? "command_followup" : "command", reqId: parsed.reqId, hasExternal: false, config, now });
  if (task.error) { await releaseFollowUp(); return json({ error: task.error }, 400); }
  if (!task.created) {
    // 같은 reqId 재시도(앱의 오프라인 큐): 끝나지 못한 내 작업은 다시 맡는다. 실패한 것은 다시 열고,
    // 대기 중이거나 선점이 만료된 것은 아래 claimTask가 맡는다. 이미 끝난 것과 남의 작업만 409.
    const row = await db.prepare("SELECT user_id, status FROM ai_tasks WHERE req_id = ?").bind(parsed.reqId).first();
    if (!row || row.user_id !== user.user_id || row.status === "done") {
      await releaseFollowUp();
      return json({ error: "duplicate_request", reqId: parsed.reqId, status: row?.user_id === user.user_id ? row.status : null }, 409);
    }
    if (row.status === "failed") await reopenTask(db, { reqId: parsed.reqId, userId: user.user_id, now });
  }
  const claim = await claimTask(db, { reqId: parsed.reqId, agtId: BUILT_IN_AGENT, source: "built_in_ai", now, leaseMs: config.claim_lease_minutes * 60_000, userId: user.user_id });
  if (!claim.claimed) await releaseFollowUp();
  if (!claim.claimed) return json({ error: "duplicate_request", reqId: parsed.reqId, status: claim.error === "already_finished" ? "done" : "in_progress" }, 409);
  const close = async (status) => {
    if (status === "failed") await releaseFollowUp();
    return finishTask(db, { reqId: parsed.reqId, agtId: BUILT_IN_AGENT, version: claim.version, status, now, userId: user.user_id });
  };

  const usage = { inputTokens: 0, outputTokens: 0 };
  const rounds = []; // 왕복마다 { model, usage } — 지출(ai-pricing.js)은 성공한 왕복의 실제 토큰으로만 센다
  let settled = false;
  // SEC1128A05(S6): 답을 만들다 예외가 나도 작업을 실패로 닫는다. 선점(30분)이 남아 같은 요청의 재시도가 409로 막히지 않게.
  try {
    const global = await userState(ctx.env, "global:ai-command").call("countDaily", { name: "ai-command", limit: Number(ctx.env.AI_COMMAND_GLOBAL_DAILY) > 0 ? Number(ctx.env.AI_COMMAND_GLOBAL_DAILY) : COMMAND_LIMITS.globalCallsPerDay, now });
    if (!global.ok) { await close("failed"); return tooMany("daily_ai_server_limit", global.retryAfter, { fallback: "on_device" }); }

    // AGT1208A01: 여행 계획·자유 대화만 세션으로 잇는다(요청 종류로만 정한다). 2차 왕복·정형 요청은 지금 길 그대로.
    const session = !followUp && agentEligible(ctx.env, reason) ? await openSession(ctx, parsed) : null;
    const box = session ? agentToolbox({
      readDay: async (date) => {
        const response = await readActivity(ctx, date);
        if (response.status === 204) return null;
        if (response.status !== 200) return { error: "records_unavailable" };
        return response.json();
      },
      // 도시 팩은 지금 Algolia 길(findPlaces) 그대로. Algolia 키가 없으면 도시 이름을 검색어에 붙인다(searchForApp과 같다).
      searchPack: (input) => findPlaces(ctx.env, !searchConfig(ctx.env) && short(input.city, 40) ? `${input.query} ${short(input.city, 40)}` : input.query, ctx.env.FETCH ?? fetch, { city: input.city, category: input.category }),
    }) : null;
    const toolset = session ? [...TOOLS.slice(0, 1), ...AGENT_TOOLS] : TOOLS;
    // CRD1128A01 2-1: 절약 모드면 장소 도구 왕복 없이 한 번에 답하고, 답 길이도 줄인다.
    const saver = gate.budget?.saver === true;
    const maxRounds = saver ? SAVER_LIMITS.toolRounds : session ? AGENT_LIMITS.toolRounds : COMMAND_LIMITS.toolRounds;
    const maxTokens = saver ? SAVER_LIMITS.maxTokens : COMMAND_LIMITS.maxTokens;
    const system = commandPrompt(parsed.context, { agent: Boolean(session) });
    // 세션에 대화가 있으면 그것을 쓴다(앱이 실어 보낸 직전 대화와 겹치지 않게).
    const earlier = session?.turns.length ? session.turns : parsed.turns;
    const messages = [...earlier.map((t) => ({ role: t.role, text: t.text })), { role: "user", text: parsed.text }];
    while (messages.length && messages[0].role !== "user") messages.shift();
    const searched = [];
    let provider = null, final = null, reparsed = false, noReply = "no_tool_call";
    for (let round = 0; round <= maxRounds; round++) {
      const result = await callModel(list, { system, messages, tools: round < maxRounds ? toolset : toolset.slice(0, 1), maxTokens, temperature: 0.2 }, { fetcher: ctx.env.FETCH ?? fetch, now, deadline });
      if (!result.ok) {
        // 진단용 한 줄(실시간 tail에서만 보임): 오류 이름·상류 상태만. 키·대화·상류 본문은 남기지 않는다.
        console.warn(JSON.stringify({ ai: "command_failed", round, error: result.error, upstreamStatus: result.upstreamStatus, upstreamType: result.upstreamType }));
        await settleFailure(ctx, db, rounds);
        await close("failed");
        return result.status === 429 ? tooMany(result.error, 30, { fallback: "on_device" }) : fail(result.status, result.error);
      }
      provider = result.provider;
      usage.inputTokens += result.usage.inputTokens;
      usage.outputTokens += result.usage.outputTokens;
      rounds.push({ provider: result.provider, model: result.model, usage: result.usage });
      final = result.toolCalls.find((c) => c.name === "bokki_reply") ?? null;
      if (final) break;
      const searches = session
        ? result.toolCalls.filter((c) => AGENT_TOOLS.some((t) => t.name === c.name)).slice(0, AGENT_LIMITS.callsPerRound)
        : result.toolCalls.filter((c) => c.name === "search_places").slice(0, 2);
      if (!searches.length) {
        console.warn(JSON.stringify({ ai: "command_no_reply", round, provider, retried: reparsed, stopReason: result.stopReason, tools: result.toolCalls.map((c) => c.name).slice(0, 4), textChars: result.text.length }));
        noReply = result.stopReason === "max_tokens" ? "truncated" : "no_tool_call";
        // BRK1208A01: 도구 호출로 읽지 못한 답은 한 번만 다시 받는다(같은 왕복을 다시). 글에서 JSON을 찾아 쓰지 않는다.
        if (reparsed) break;
        reparsed = true;
        round--;
        continue;
      }
      const results = [];
      for (const call of searches) {
        if (box) {
          // 남은 시간 안에 못 끝낸 도구도 실패로 적는다(조용히 비우지 않는다).
          const late = { error: "tool_timeout" };
          const output = await within(box.run(call), deadline - Date.now(), late);
          if (output === late) box.failures.push({ tool: call.name, error: "tool_timeout", tries: 1 });
          results.push({ id: call.id, output });
          continue;
        }
        const found = await within(searchPlaces(ctx.env, call.input), deadline - Date.now(), { source: null, places: [] });
        if (found.source) searched.push(found.source);
        results.push({ id: call.id, output: { source: found.source ?? "none", places: found.places } });
      }
      messages.push({ role: "assistant", toolCalls: searches }, { role: "tool", results });
    }
    // 세션 길: 답은 못 만들었어도 도구가 실패한 사유는 앱에 그대로 준다.
    if (!final) { await settleFailure(ctx, db, rounds); await close("failed"); return fail(502, "ai_no_reply", { reason: noReply, retried: reparsed, ...(box?.failures.length ? { toolFailures: box.failures } : {}) }); }

    // 모델이 초안을 검사만 하고 답에 싣지 않았으면 마지막으로 통과한 초안을 싣는다.
    const answer = box?.drafts.length && !final.input?.trip ? { ...final.input, trip: box.drafts.at(-1) } : final.input;
    const shaped = shapeResult(answer, { ...COMMAND_LIMITS, autoConfidence: config.auto_confidence }, followUp ? "" : parsed.text);
    if (shaped.search) {
      shaped.search = await within(searchForApp(ctx.env, shaped.search, ctx.env.FETCH ?? fetch), deadline - Date.now(), shaped.search);
      if (shaped.search.notice) console.warn(JSON.stringify({ ai: "command_search", scope: shaped.search.scope, source: shaped.search.source, notice: shaped.search.notice }));
    }
    // Step 5: 학습 동의가 있으면 비식별 패턴만 봉인해 남긴다. 실패해도 답은 돌려준다.
    if (parsed.learning) {
      try {
        await recordLearningEvent(ctx.env, { id: parsed.reqId, userId: user.user_id, agtId: BUILT_IN_AGENT, source: "built_in_ai", taskType: "command", pattern: commandPattern(parsed, shaped), now });
      } catch { /* 학습 기록은 답보다 덜 중요하다 */ }
    }
    // 성공한 응답만 센다(QTA1124A01 3-3). 2차 왕복은 1차에서 이미 셌다. 지출은 2차 왕복도 쌓는다(실제로 토큰을 썼다).
    const quota = await settleSuccess(ctx, db, gate, { rounds, counted: !followUp, reason });
    settled = true;
    const body = {
      format: "bokki-ai-command-result", version: 1, reqId: parsed.reqId, source: "built_in_ai", agtId: BUILT_IN_AGENT,
      ...shaped, ...(searched.length ? { placeSources: [...new Set(searched)] } : {}),
      redacted: parsed.redacted, provider, usage, quota,
      ...(session ? {
        session: await closeSession(ctx, session, parsed.text, shaped.reply),
        ...(box.used.length ? { tools: [...new Set(box.used)] } : {}),
        ...(box.failures.length ? { partial: true, toolFailures: box.failures } : {}),
      } : {}),
    };
    await saveReply(ctx, parsed.reqId, body); // done으로 닫기 전에 둔다(닫힌 뒤 다시 온 요청이 반드시 찾게)
    await close("done");
    return json(body, 200);
  } catch {
    console.warn(JSON.stringify({ ai: "command_failed", error: "exception" }));
    try { if (!settled) await settleFailure(ctx, db, rounds); } catch { /* 지출 기록보다 잠금 풀기가 먼저 */ }
    try { await close("failed"); } catch { /* 선점은 만료되면 풀린다 */ }
    return fail(503, "unavailable");
  }
}
