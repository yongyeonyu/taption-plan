// 사용자 업로드와 앱 오류만 읽는다. 원본 센서·사용자 식별자는 조회하지 않는다.
import { createHash } from "node:crypto";

const filters = {
  log: "event = 'plan_diagnostics_log' AND properties.source = 'diagnostics'",
  raw: "event = 'plan_diagnostics_raw_meta' AND properties.source = 'sensor_raw'",
  icon: "event = 'plan_icon_request' AND properties.source = 'ledger_icon_request'",
  error: "(event = 'error' OR (event = 'feature_used' AND properties.result = 'fail'))",
};
const lists = {
  all: Object.values(filters).map(s => "(" + s + ")").join(" OR "),
  manual: [filters.log, filters.raw, filters.icon].map(s => "(" + s + ")").join(" OR "),
};
const types = { plan_diagnostics_log: "log", plan_diagnostics_raw_meta: "raw", plan_icon_request: "icon", error: "error", feature_used: "error" };
const pageSize = 40;
const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
const clean = (v, n = 80) => String(v ?? "").replace(/[\u0000-\u001f\u007f\u202a-\u202e]/g, " ").slice(0, n);
const natural = v => Number.isSafeInteger(+v) && +v >= 0 ? +v : 0;
const failure = (status, error) => ({ status, body: { error } });
const invalid = () => failure(400, "조회 조건을 확인해 주세요.");

// 개인 키는 OFFSET을 허용하지 않는다. 같은 초에 도착한 묶음도 한 번씩만 읽는다.
function inbox(filter, days, cursor) {
  const [at, id, event] = cursor;
  const after = at ? `HAVING (toUnixTimestamp(max(timestamp)), report_id, event) < (${at}, '${id}', '${event}')` : "";
  const where = lists[filter] ?? filters[filter];
  // 원본은 날짜별 요약만, 진단 로그는 조각 번호를 중복 없이 세어 전송 한 번을 한 줄로 보여 준다.
  return `SELECT event, if(event IN ('plan_diagnostics_log','plan_diagnostics_raw_meta'),
        toString(properties.session_id), toString(uuid)) AS report_id,
      toUnixTimestamp(max(timestamp)), max(properties.app_version),
      max(properties.build), max(properties.app_build), max(properties.device_model),
      max(toInt(properties.chunks)), uniqExact(toInt(properties.chunk)), max(properties.samples_total),
      max(properties.error_type), max(properties.error_code), max(properties.feature),
      max(properties.screen), max(properties.action), max(properties.request_type)
    FROM events WHERE properties.app = 'bokki-plan' AND (${where})
      AND timestamp >= now() - INTERVAL ${days} DAY AND timestamp <= now()
    GROUP BY event, report_id ${after}
    ORDER BY toUnixTimestamp(max(timestamp)) DESC, report_id DESC, event DESC
    LIMIT ${pageSize + 1}`;
}

function summary(row) {
  const [event, id, at, version, build, iconBuild, model, total, count, samples, error, code, feature, screen, action, request] = row;
  if (!Object.hasOwn(types, event) || !uuid.test(id) || !natural(at)) throw new Error();
  const kind = types[event];
  const item = { kind, id, at: natural(at) * 1000, version: clean(version, 24), build: clean(build || iconBuild, 16) };
  if (kind === "log") Object.assign(item, { model: clean(model), total: natural(total), count: natural(count) });
  if (kind === "raw") item.samples = natural(samples);
  if (kind === "icon") item.request = clean(request);
  if (kind === "error") Object.assign(item, { error: clean(error), code: clean(code), feature: clean(feature), screen: clean(screen), action: clean(action) });
  return item;
}

const fields = {
  icon: "properties.merchant, properties.current_icon, properties.wanted_icon, properties.note",
  error: "properties.feature, properties.screen, properties.action, properties.error_domain, properties.error_type, properties.error_code, properties.build_channel",
};
function detail(kind, id, part) {
  if (kind === "raw") return `SELECT event, toInt(properties.batch), max(toInt(properties.days)),
      max(toInt(properties.samples_total)), max(toInt(properties.batches_total)), max(toString(properties.truncated)),
      max(toInt(properties.samples_count)), max(toInt(properties.batches)), max(toInt(properties.bytes)),
      max(toInt(properties.raw_bytes_uncompressed)), uniqExact(toInt(properties.samples_count)),
      uniqExact(toInt(properties.bytes)), uniqExact(toInt(properties.batches)), uniqExact(properties.day)
    FROM events WHERE properties.app = 'bokki-plan' AND properties.source = 'sensor_raw'
      AND properties.session_id = '${id}' AND event IN ('plan_diagnostics_raw_meta','plan_diagnostics_raw_batch')
      AND timestamp >= now() - INTERVAL 91 DAY AND timestamp <= now()
    GROUP BY event, toInt(properties.batch) LIMIT 20002`;
  const key = kind === "log" || kind === "raw" ? "properties.session_id" : "toString(uuid)";
  const where = `FROM events WHERE properties.app = 'bokki-plan' AND (${filters[kind]})
    AND ${key} = '${id}' AND timestamp >= now() - INTERVAL 91 DAY AND timestamp <= now()`;
  if (kind !== "log") return `SELECT ${fields[kind]} ${where} ORDER BY timestamp DESC LIMIT 1`;
  return `SELECT properties.chunk, properties.chunks, properties.chunk_bytes, properties.sha256, properties.log_text
    ${where} AND toInt(properties.chunk) >= ${part} AND toInt(properties.chunk) < ${part + 8}
    ORDER BY timestamp DESC LIMIT 65`;
}

// 전송을 다시 시도해도 같은 묶음 번호는 한 번만 센다. 실제 표본은 가져오지 않는다.
function rawReceipt(rows) {
  const meta = rows.find(row => row[0] === "plan_diagnostics_raw_meta");
  if (!meta) return failure(404, "날짜별 전송 요약이 없습니다.");
  const [, , days, expected, total, truncated, , , , bytes, , , , receivedDays] = meta;
  const valid = n => n != null && n !== "" && Number.isSafeInteger(+n) && +n >= 0;
  if (![days, expected, total, bytes, receivedDays].every(valid) || +total > 20000) throw new Error();
  const batches = rows.filter(row => row[0] === "plan_diagnostics_raw_batch");
  let samples = 0, receivedBytes = 0;
  const seen = new Set();
  for (const [, index, , , , , count, size, length, , counts, lengths, sizes] of batches) {
    if (![index, count, length].every(valid) || +index >= +total || +size !== +total ||
        +counts !== 1 || +lengths !== 1 || +sizes !== 1 || seen.has(+index)) throw new Error();
    seen.add(+index);
    samples += +count;
    receivedBytes += +length;
  }
  const complete = seen.size === +total && samples === +expected && receivedBytes === +bytes && +days === +receivedDays;
  const omitted = ["true", "1"].includes(String(truncated).toLowerCase());
  const status = complete ? "전송 수량 일치" : samples < +expected
    ? `표본 ${+expected - samples}개 미수신` : "수신 수량 확인 필요";
  return { complete, fields: [
    ["수신 상태", status],
    ["받은 묶음 / 예정", `${seen.size} / ${total}`],
    ["받은 표본 / 예정", `${samples} / ${expected}`],
    ["받은 일수 / 예정", `${receivedDays} / ${days}`], ["기기에서 일부 생략", omitted ? "예" : "아니요"],
  ] };
}

function logPage(rows, part) {
  const total = natural(rows[0][1]);
  if (!total || part >= total || rows.length > 64) throw new Error();
  const chunks = new Map();
  for (const [index, size, bytes, hash, text] of rows) {
    if (index == null || !Number.isInteger(+index) || +index < part || +index >= Math.min(total, part + 8) ||
        +size !== total || typeof text !== "string" || Buffer.byteLength(text) !== +bytes ||
        createHash("sha256").update(text).digest("hex") !== hash ||
        (chunks.has(+index) && chunks.get(+index) !== text)) throw new Error();
    chunks.set(+index, text);
  }
  const parts = Array.from({ length: Math.min(8, total - part) }, (_, i) => chunks.get(part + i) ?? null);
  return { parts, total, part };
}

async function readRows(response) {
  let length = 0;
  const chunks = [];
  for await (const chunk of response.body) {
    length += chunk.length;
    if (length > 6 * 1024 * 1024) throw new Error();
    chunks.push(chunk);
  }
  const data = JSON.parse(Buffer.concat(chunks).toString("utf8"));
  if (!Array.isArray(data.results) || data.error || data.results.some(row => !Array.isArray(row))) throw new Error();
  return data.results;
}

export async function readReports(params, { project, key, host, fetcher, dryRun }) {
  const kind = params.get("kind") ?? "all";
  const id = params.get("id");
  const part = Number(params.get("part") ?? 0);
  const cursor = params.has("cursor") ? params.get("cursor").split(".") : [];
  if (cursor.length && (id !== null || cursor.length !== 3 || !/^[1-9]\d{0,9}$/.test(cursor[0]) ||
      !uuid.test(cursor[1]) || !Object.hasOwn(types, cursor[2]))) return invalid();
  const days = Number(params.get("days") ?? 7);
  if (!(Object.hasOwn(lists, kind) || Object.hasOwn(filters, kind)) || ![1, 7, 30, 90].includes(days) ||
      params.has("page") || !Number.isInteger(part) ||
      part < 0 || part > 99999 || part % 8 || (id !== null && (!Object.hasOwn(filters, kind) || !uuid.test(id)))) return invalid();
  if (dryRun) return { state: "practice" };
  if (!project || !key) return { state: "setup", projectSet: !!project, keySet: !!key };
  if (!/^[1-9][0-9]{0,14}$/.test(project) || /^(phc_|phx_project_)/.test(key)) return invalid();
  const region = /^(us|eu)(?:\.i)?\.posthog\.com$/.exec(host || "us.i.posthog.com")?.[1];
  if (!region) return failure(422, "Plan의 PostHog 리전을 확인해 주세요.");
  const query = id ? detail(kind, id, part) : inbox(kind, days, cursor);
  let response;
  try {
    response = await fetcher(`https://${region}.posthog.com/api/projects/${project}/query/`, {
      method: "POST", redirect: "error", signal: AbortSignal.timeout(20000),
      headers: { authorization: `Bearer ${key}`, "content-type": "application/json" },
      body: JSON.stringify({ query: { kind: "HogQLQuery", query }, refresh: "force_blocking" }),
    });
  } catch { return failure(502, "PostHog에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요."); }
  if (!response.ok) {
    const message = {
      401: "PostHog 조회 키를 확인해 주세요.", 403: "Plan 프로젝트의 Query Read 권한이 필요합니다.",
      404: "PostHog 프로젝트 번호와 리전을 확인해 주세요.", 429: "PostHog 조회 한도에 도달했습니다. 잠시 후 다시 시도해 주세요.",
    };
    return failure(502, message[response.status] ?? `PostHog 조회 실패 (HTTP ${response.status})`);
  }
  try {
    const rows = await readRows(response);
    if (!id) {
      const items = rows.slice(0, pageSize).map(summary);
      const last = rows[pageSize - 1];
      const next = rows.length > pageSize ? [last[2], last[1], last[0]].join(".") : null;
      return { state: "ready", items, next };
    }
    if (!rows.length && kind === "log") return { missing: true, part };
    if (!rows.length) return failure(404, "해당 자료가 없거나 전송이 끝나지 않았습니다.");
    if (kind === "log") return logPage(rows, part);
    if (kind === "raw") return rawReceipt(rows);
    const names = {
      icon: ["가맹점", "기존 아이콘", "요청 아이콘", "메모"],
      error: ["기능", "화면", "동작", "오류 영역", "오류 종류", "코드", "배포 경로"],
    }[kind];
    return { fields: names.map((name, i) => [name, clean(rows[0][i], 500)]).filter(([, value]) => value !== "") };
  } catch { return failure(502, "자료의 형식이나 무결성을 확인할 수 없습니다. 새로고침해 주세요."); }
}
