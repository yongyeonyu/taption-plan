// 규칙 저장소(AIX1114A01 P3). AI가 판단한 것을 규칙(JSON)으로 서버에 계속 두고, 앱이 같은 버전을 받아 1차로 쓴다.
// 목록은 Durable Object에 규칙 하나씩 둔다(기한 없음, 쓰기가 차례로 일어남). 본문(match·result·note·source)은 봉인한다.
// 규칙 종류와 칸은 아래 RULE_TYPES 한 곳에 있고, 앱의 Swift 평가기와 `test/fixtures/rules.json`으로 맞춘다.
import { publish } from "./realtime.js";
import { notify, pushForRules } from "./apns.js";
import { openJson, randomHex, sealJson } from "./crypto.js";
import { json } from "./http.js";

export const RULE_ENGINE = 1;
export const RULE_LIMITS = { rules: 500, perRequest: 20, bytes: 1500, gone: 200, contains: 10 };
export const RULE_CATEGORIES = ["food", "cafe", "transport", "shopping", "living", "health", "culture", "travel", "lodging", "education", "gift", "salary", "other"];
export const RULE_MODES = ["walk", "subway", "bus", "car", "train", "flight", "cycling"];

const codePoints = (text) => [...text].length;
const isObject = (v) => !!v && typeof v === "object" && !Array.isArray(v);
// 낱말: 2~40자, 숫자·공백만은 안 되고, 숫자 9자리가 이어지면(계좌·카드·전화) 안 된다.
const word = (min = 2, max = 40) => (v) => typeof v === "string" && codePoints(v.trim()) >= min && codePoints(v) <= max
  && !/^[\d\s]+$/.test(v) && !/\d{9,}/.test(v);
// 노선·번호처럼 숫자만이어도 되는 짧은 이름(「80」, 「1호선」). 긴 숫자는 여전히 안 된다.
const label = (max) => (v) => typeof v === "string" && codePoints(v.trim()) >= 1 && codePoints(v) <= max && !/\d{9,}/.test(v);
const words = (v) => Array.isArray(v) && v.length >= 1 && v.length <= RULE_LIMITS.contains && v.every(word()) && new Set(v).size === v.length;
const oneOf = (values) => (v) => values.includes(v);
const flag = (v) => typeof v === "boolean";
// 정규식: 300자, 묶음 12개까지. 되돌아보기·역참조·겹친 반복(지수 시간)은 받지 않는다.
// 겹친 반복: 반복되는 묶음(`(...)+`·`(...)*`·`(...){n,}`) 안에 — 몇 겹 안쪽이든 — 반복·`?`·`|`가 있는 것.
// `((a+))+`·`(a|aa)+`·`(\S+ ?)+`·`(a?){20}`를 모두 막는다(SEC1124A01, S4). 문자 묶음 `[...]` 안과 `\` 뒤 글자는 세지 않는다.
// 앱의 `LedgerRegexGuard.swift`가 같은 검사를 한다. 바꾸면 둘 다 바꾼다.
export const PATTERN_LIMITS = { chars: 300, groups: 12, wide: 4, count: 1000, bounded: 50 };
// 넓은 글자(`.`·`\S`·`\D`·`\W`·`\w`·`\X`·`\p{}`·`[^...]`)에 끝없는 반복이 붙은 것은 4개까지(`.*.*.*.*.*`처럼 나란한 반복은 다항 시간).
const WIDE_ESCAPES = "SDWwXpPR";

/** 위험하면 그 까닭(낱말), 아니면 null. */
export function patternRisk(v) {
  if (typeof v !== "string" || v.length < 1 || v.length > PATTERN_LIMITS.chars) return "length";
  if ((v.match(/\((?!\?[:=!])/g) ?? []).length > PATTERN_LIMITS.groups) return "groups";
  if (/\(\?<[=!]/.test(v) || /\\[1-9]/.test(v) || /\\k[<{']/.test(v)) return "backref";
  // ICU만 아는 꼴: `\Q...\E` 따옴, `(?#...)` 주석, `(?x)` 띄어 쓰기는 아래 훑기가 ICU와 다르게 읽으므로 받지 않는다.
  if (/\\Q/.test(v) || /\(\?#/.test(v) || /\(\?[a-zA-Z-]*x/.test(v)) return "syntax";
  const stack = [];
  let closed = null, atom = null, wide = 0;
  for (let i = 0; i < v.length; i += 1) {
    const c = v[i];
    const justClosed = closed, before = atom;
    closed = null;
    atom = "plain";
    if (c === "\\") {
      const e = v[i + 1];
      i += 1;
      if (e === undefined) return "syntax";
      if ("pPxN".includes(e) && v[i + 1] === "{") {
        const end = v.indexOf("}", i + 1);
        if (end < 0) return "syntax";
        i = end;
      }
      if (WIDE_ESCAPES.includes(e)) atom = "wide";
      continue;
    }
    if (c === "[") {
      const negated = v[i + 1] === "^";
      let ended = false;
      for (i += 1; i < v.length; i += 1) {
        if (v[i] === "\\") { i += 1; continue; }
        if (v[i] === "[") return "syntax"; // ICU의 겹친 묶음·집합 연산(`[[a]&&[b]]`)
        if (v[i] === "]") { ended = true; break; }
      }
      if (!ended) return "syntax";
      atom = negated ? "wide" : "plain";
      continue;
    }
    if (c === ".") { atom = "wide"; continue; }
    if (c === "(") { stack.push({ risky: false }); atom = null; continue; }
    if (c === ")") {
      closed = stack.pop() ?? { risky: false };
      atom = "group";
      continue;
    }
    // 반복 기호: `+`·`*`·`{n,m}`은 반복, `?`·`{0,1}`은 「있거나 없거나」. `(?`의 물음표와 `+?`·`++`(게으른·소유 반복)는 기호가 아니다.
    let repeats = false, unbounded = false, optional = false;
    if (c === "+" || c === "*") { repeats = true; unbounded = true; }
    else if (c === "?") optional = true;
    else if (c === "{") {
      const m = /^\{(\d*)(,?)(\d*)\}/.exec(v.slice(i));
      if (m && (m[1] !== "" || m[3] !== "")) {
        const low = Number(m[1] || 0), high = m[2] === "" ? low : (m[3] === "" ? null : Number(m[3]));
        if (low > PATTERN_LIMITS.count || (high ?? 0) > PATTERN_LIMITS.count) return "count";
        if (high !== null && high <= 1) optional = high === 1 && low === 0;
        else { repeats = true; unbounded = high === null || high > PATTERN_LIMITS.bounded; }
        i += m[0].length - 1;
        if (!repeats && !optional) { atom = before; continue; }
      }
    }
    if (repeats || optional) {
      if (before === null || before === "quantifier") { atom = before; continue; }
      atom = "quantifier";
    } else if (c === "|") atom = null;
    if (repeats && justClosed?.risky) return "nested";
    if (unbounded && before === "wide" && (wide += 1) > PATTERN_LIMITS.wide) return "wide";
    if (repeats || optional || c === "|") for (const group of stack) group.risky = true;
    // 닫힌 묶음이 위험했다면 그 바깥 묶음도 위험하다.
    if (justClosed?.risky) for (const group of stack) group.risky = true;
    if (repeats && justClosed) for (const group of stack) group.risky = true;
  }
  return null;
}

/** 겹친 반복만 따로(예전 이름). */
export const nestedRepeat = (v) => patternRisk(v) === "nested";

export function safePattern(v) {
  return patternRisk(v) === null;
}

/** 종류마다 match·result에 받는 칸. `!`가 붙은 이름은 꼭 있어야 한다. `any`는 그 가운데 하나는 있어야 하는 칸들. */
export const RULE_TYPES = {
  payment_text: { match: { "pattern!": safePattern, "sample!": (v) => typeof v === "string" && v.length >= 1 && v.length <= 1000 },
    result: { "kind!": oneOf(["expense", "income", "ignore"]), name: word(1, 40) } },
  skip_word: { match: { "word!": word(1, 20) }, result: {} },
  text_ignore: { match: { "contains!": words, source: word(1, 40) }, result: { reason: word(1, 60) } },
  internal_transfer: { match: { "contains!": words }, result: {} },
  own_account: { match: { "name!": word(1, 30) }, result: {} },
  source_switch: { match: { "app!": word(1, 40) }, result: { "expense!": flag, "income!": flag } },
  merchant_category: { match: { contains: words, equals: word(1, 60), field: oneOf(["merchant", "text"]) }, any: ["contains", "equals"],
    result: { "category!": oneOf(RULE_CATEGORIES), title: word(1, 60) } },
  receipt_hint: { match: { "contains!": words }, result: { "isReceipt!": flag, category: oneOf(RULE_CATEGORIES) } },
  calendar_title: { match: { "title!": word(1, 80) }, result: { detailId: (v) => v === "none" || /^[\w.-]{1,60}$/.test(v) } },
  place_pair_mode: { match: { "from!": word(1, 60), "to!": word(1, 60) }, result: { "mode!": oneOf(RULE_MODES), line: label(20) } },
  ride_line: { match: { "board!": word(1, 60), "alight!": word(1, 60), "mode!": oneOf(["bus", "subway"]) }, result: { "line!": label(20) } },
};

function part(spec, value) {
  if (!isObject(value)) return null;
  const out = {};
  for (const [key, check] of Object.entries(spec)) {
    const name = key.replace("!", ""), given = value[name] !== undefined && value[name] !== null;
    if (!given) { if (key.endsWith("!")) return null; continue; }
    if (!check(value[name])) return null;
    out[name] = value[name];
  }
  return out;
}

/** 모양이 맞으면 알려진 칸만 남긴 규칙 본문 {type, match, result, note?, appliesTo}, 아니면 null. */
export function cleanRule(value) {
  const spec = RULE_TYPES[value?.type];
  if (!spec) return null;
  const match = part(spec.match, value.match), result = part(spec.result, value.result ?? {});
  if (!match || !result) return null;
  if (spec.any && !spec.any.some((name) => name in match)) return null;
  if (value.note !== undefined && value.note !== null && !(typeof value.note === "string" && codePoints(value.note) <= 120 && !/\d{9,}/.test(value.note))) return null;
  const appliesTo = value.appliesTo ?? RULE_ENGINE;
  if (!Number.isInteger(appliesTo) || appliesTo < 1 || appliesTo > 99) return null;
  const rule = { type: value.type, appliesTo, match, result, ...(value.note ? { note: value.note } : {}) };
  return JSON.stringify(rule).length <= RULE_LIMITS.bytes ? rule : null;
}
const ruleID = (v) => typeof v === "string" && /^[\w.:-]{1,64}$/.test(v);

const aad = (ctx, id) => `rule|${ctx.master}|${id}`;
const iso = (ms) => new Date(ms).toISOString();

async function openRules(ctx, listed) {
  const dek = await ctx.ring.dek();
  const rules = [];
  for (const row of listed.rules) {
    const body = await openJson(dek, aad(ctx, row.id), row.sealed);
    if (!body) continue;
    rules.push({ id: row.id, type: row.type, appliesTo: body.appliesTo ?? RULE_ENGINE, enabled: row.enabled, match: body.match, result: body.result,
      source: { by: row.by, ...(row.keyId ? { keyId: row.keyId } : {}), ...(body.taskId ? { taskId: body.taskId } : {}) },
      ...(body.note ? { note: body.note } : {}), createdAt: iso(row.createdAt), updatedAt: iso(row.updatedAt) });
  }
  return rules;
}

// GET /rules?since=<버전>: 같으면 304, 아니면 전체. 앱이 지금 쓰는 버전·건너뛴 규칙도 알려 준다.
export async function readRules(ctx, since) {
  const listed = await ctx.state.call("ruleList", {});
  const tag = `"${listed.version}"`;
  if (since !== null && since !== undefined && String(since) === String(listed.version)) return new Response(null, { status: 304, headers: { etag: tag, "cache-control": "no-store" } });
  return json({ format: "bokki-rules", version: listed.version, engine: RULE_ENGINE, updatedAt: iso(listed.updatedAt ?? ctx.now),
    rules: await openRules(ctx, listed), app: listed.app }, 200, { etag: tag });
}

async function sealRules(ctx, values, by) {
  const items = [];
  for (const value of values) {
    const rule = cleanRule(value);
    if (!rule || (value.id !== undefined && !ruleID(value.id))) return null;
    const id = value.id ?? "r_" + randomHex(8);
    const taskId = ruleID(value.taskId) ? value.taskId : undefined;
    const { type, ...body } = rule;
    items.push({ id, type, by, keyId: by === "ai" ? ctx.auth?.keyId ?? null : null, ...(typeof value.enabled === "boolean" ? { enabled: value.enabled } : {}),
      sealed: await sealJson(await ctx.ring.dek(), aad(ctx, id), { ...body, ...(taskId ? { taskId } : {}) }) });
  }
  return items;
}

// POST /rules {rules:[…]}: AI(쓰기 키)나 앱(주인)이 규칙을 더하거나 같은 id를 고친다.
export async function putRules(ctx, value) {
  if (!Array.isArray(value?.rules) || value.rules.length < 1 || value.rules.length > RULE_LIMITS.perRequest) return json({ error: "not_rule_list" }, 422);
  const master = ctx.auth?.kind === "master";
  const items = await sealRules(ctx, value.rules, master ? "user" : "ai");
  if (!items) return json({ error: "bad_rule" }, 422);
  const result = await ctx.state.call("rulePut", { items, now: ctx.now, master });
  if (result.error) return json({ error: result.error, ...(result.ids ? { ids: result.ids } : {}) }, result.error === "too_many_rules" ? 409 : 422);
  if (result.ids.length) { notify(ctx, pushForRules()); publish(ctx, { type: "patch", entity: "rules" }); }
  return json({ ok: true, version: result.version, ids: result.ids, refused: result.refused }, 201);
}

// POST /rules/ops {baseVersion, strictVersion?, ops:[{op: enable|disable|delete, id} | {op: put, rule}]}: 앱에서 사용자가 고친 것.
export async function applyRuleOps(ctx, value) {
  if (!Array.isArray(value?.ops) || value.ops.length < 1 || value.ops.length > 50) return json({ error: "not_rule_ops" }, 422);
  if (value.strictVersion === true && (!Number.isInteger(value.baseVersion) || value.baseVersion < 0)) return json({ error: "bad_rule_version" }, 422);
  const ops = [];
  for (const op of value.ops) {
    if (op?.op === "put") {
      const items = await sealRules(ctx, [op.rule], op.rule?.source?.by === "ai" ? "ai" : "user");
      if (!items) return json({ error: "bad_rule" }, 422);
      ops.push({ op: "put", item: items[0] });
    } else if (["enable", "disable", "delete"].includes(op?.op) && ruleID(op.id)) ops.push({ op: op.op, id: op.id });
    else return json({ error: "bad_rule_op" }, 422);
  }
  const result = await ctx.state.call("ruleOps", { ops, now: ctx.now, strictVersion: value.strictVersion === true, baseVersion: value.baseVersion });
  if (result.error) return json({ error: result.error, ...(result.error === "stale_version" ? { version: result.version } : {}) }, 409);
  // 기존 앱은 대기 중인 변경을 모두 보낸 뒤 최신 버전을 다시 받으며, 새 앱에서 strictVersion을 명시할 때만 비교 후 저장한다.
  const stale = Number.isInteger(value.baseVersion) && value.baseVersion !== result.before;
  return json({ ok: true, version: result.version, stale }, 200);
}

// DELETE /rules?ids=a,b: AI는 자기(ai)가 만든 규칙만, 앱(주인)은 모두.
export async function deleteRules(ctx, ids) {
  const list = (ids ?? "").split(",").filter(Boolean);
  if (list.length < 1 || list.length > 50 || !list.every(ruleID)) return json({ error: "bad_rule_ids" }, 422);
  const result = await ctx.state.call("ruleOps", { ops: list.map((id) => ({ op: "delete", id })), now: ctx.now, onlyAI: ctx.auth?.kind !== "master", keyId: ctx.auth?.keyId });
  if (result.changed) { notify(ctx, pushForRules()); publish(ctx, { type: "patch", entity: "rules" }); }
  return json({ ok: true, version: result.version, removed: result.changed }, 200);
}

export async function setRuleEnabled(ctx, value) {
  if (!ruleID(value?.id) || typeof value.enabled !== "boolean") return json({ error: "bad_rule_op" }, 422);
  // S1: AI(주인 키가 아닌 키)는 사용자가 만든 규칙을 켜고 끌 수 없다. 지우기(deleteRules)와 같은 검사다.
  const result = await ctx.state.call("ruleOps", { ops: [{ op: value.enabled ? "enable" : "disable", id: value.id }], now: ctx.now, onlyAI: ctx.auth?.kind !== "master", keyId: ctx.auth?.keyId });
  if (result.changed) notify(ctx, pushForRules());
  return result.changed ? json({ ok: true, version: result.version }, 200) : json({ error: "no_rule" }, 404);
}

// POST /rules/ack {version, engine, skipped:[id]}: 앱이 어느 버전까지 받아 쓰는지, 못 쓰는 규칙은 무엇인지.
export async function ackRules(ctx, value) {
  if (!Number.isInteger(value?.version) || value.version < 0 || !Number.isInteger(value.engine) || value.engine < 1
    || (value.skipped !== undefined && !(Array.isArray(value.skipped) && value.skipped.length <= RULE_LIMITS.rules && value.skipped.every(ruleID)))) return json({ error: "bad_rule_ack" }, 422);
  await ctx.state.call("ruleAck", { version: value.version, engine: value.engine, skipped: value.skipped ?? [], now: ctx.now });
  return json({ ok: true }, 200);
}
