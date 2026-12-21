// Body contracts the app reads (TRP1110A04, TRP1110A07, CLN1110A01).

import { realDay, registry } from "./actions.js";
import { safePattern } from "./rules.js";
export const RESULT_LIMIT = 50;
const RETENTION_DAYS = new Set([1, 7, 30]);
const DATE = /^\d{4}-\d{2}-\d{2}$/;
const TIME = /^([01]\d|2[0-3]):[0-5]\d$/;
const DATETIME = /^\d{4}-\d{2}-\d{2}T([01]\d|2[0-3]):[0-5]\d(:[0-5]\d)?(Z|[+-]\d{2}:\d{2})$/;

const nonEmpty = (value, max) => typeof value === "string" && value.trim().length > 0 && value.length <= max;
// 지울 때 `?ids=a,b`로 넘기므로 id에는 쉼표를 쓰지 않는다. 결과의 id는 예전에 받은 명령도 있어 느슨하게 본다.
const itemID = (value) => nonEmpty(value, 100) && !value.includes(",");
// 새 명령의 id(N10): 영문·숫자·`_`·`.`·`:`·`-` 1~100자. 공백이 없다.
export const COMMAND_ID = /^[\w.:-]{1,100}$/;
const commandID = (value) => typeof value === "string" && COMMAND_ID.test(value);
const given = (value) => value !== undefined && value !== null;
const optional = (value, check) => !given(value) || check(value);
const targetID = (v) => nonEmpty(v, 100);
const title = (max) => (v) => nonEmpty(v, max);
const note = (v) => typeof v === "string" && v.length <= 1000;
// 메모 글 상한. 앱 `TaptionPlanMemoRecord.maximumTextLength`·다듬기 입력 상한과 같다(CRV1118A01, 대표 결정 2026-12-14).
export const MEMO_CHARS = 1500;
export const isDate = (v) => typeof v === "string" && DATE.test(v) && !Number.isNaN(Date.parse(v + "T00:00:00Z")) && realDay(v);
export const isTime = (v) => typeof v === "string" && TIME.test(v);
const isInstant = (v) => typeof v === "string" && DATETIME.test(v) && !Number.isNaN(Date.parse(v));
// 일정 수정은 ISO 시각(오프셋 포함) 또는 그날의 HH:mm을 받는다(CLN1110A01).
const isClock = (v) => isInstant(v) || isTime(v);

// Same contract the app reads: format "bokki-trip", version 1, a tripId and at least one item.
export function isTripPlan(value) {
  return value?.format === "bokki-trip" && (value?.version === 1 || value?.version === 2)
    && typeof value?.tripId === "string" && value.tripId.trim().length > 0 && value.tripId.length <= 100
    && nonEmpty(value.title, 200) && Array.isArray(value.items) && value.items.length > 0
    && value.items.length <= 500
    // 모르는 type은 앱에서 other로 처리하므로 문자열의 길이만 제한한다.
    && value.items.every((item) => nonEmpty(item?.id, 100) && nonEmpty(item?.title, 200) && nonEmpty(item?.type, 40))
    && (value.mode === undefined || value.mode === "merge" || value.mode === "replace")
    && (value.baseRevision === undefined || (typeof value.baseRevision === "string" && value.baseRevision.trim().length > 0 && value.baseRevision.length <= 64));
}

// 하루들 외에 선택 칸 goals·trips·placeBook을 받는다(AIR1110A03). 서버는 내용을 해석하지 않고 그대로 잠가 둔다.
export const ACTIVITY_EXTRAS = ["goals", "trips", "placeBook"];
const extraOK = (name, value) => value === null || (name === "placeBook" ? typeof value === "object" : Array.isArray(value) && value.length <= 500);

// 다듬어 줄 메모(MEM1110A02). 앱이 통째로 올리고, AI는 읽어 다듬은 글을 updateMemo로 보낸다.
export const POLISH_LIMIT = 20;
export function isPolishList(value) {
  return value?.format === "bokki-polish" && value?.version === 1 && Array.isArray(value?.memos)
    && value.memos.length >= 1 && value.memos.length <= POLISH_LIMIT
    && new Set(value.memos.map((m) => m?.id)).size === value.memos.length
    && value.memos.every((m) => m && targetID(m.id) && typeof m.text === "string"
      && codePoints(m.text.trim()) >= 1 && codePoints(m.text) <= MEMO_CHARS && (m.date === undefined || isDate(m.date)));
}

export function isActivityUpload(value) {
  return value?.format === "bokki-activity" && value?.version === 1 && RETENTION_DAYS.has(value?.retentionDays)
    && Array.isArray(value?.days) && value.days.length >= 1 && value.days.length <= 7
    && value.days.every((day) => day && typeof day === "object" && isDate(day.date))
    && ACTIVITY_EXTRAS.every((name) => value[name] === undefined || extraOK(name, value[name]));
}

// 기록·계획을 고르는 방법: id 또는 (날짜와 시작 시각).
// 가계부 몫을 나누는 사람 이름(ACT1114A07): 1~30자, 20명까지, 서로 다름.
const shareNames = (min) => (v) => Array.isArray(v) && v.length >= min && v.length <= 20 && v.every((n) => nonEmpty(n, 30))
  && new Set(v.map((n) => n.trim())).size === v.length;
const PAYMENT_METHODS = ["cash", "card"];
const EXPENSE_CHANGES = ["amount", "currency", "title", "category", "kind", "tripId", "shareNames", "note", "date", "time", "refundOf", "paymentMethod"];
const distinctIDs = (ids, min, max) => Array.isArray(ids) && ids.length >= min && ids.length <= max
  && ids.every(targetID) && new Set(ids).size === ids.length;

// 앱에서만 바꿀 수 있는 위험한 것(전체 삭제·백업·키·PIN·권한·공유 수준·보관 기간·결제)은 동작이 없다(AIR1110A03).
// 설정은 안전한 것만: 언어·테마·지도 모양·표시 켜고 끄기. 값은 앱의 저장값 그대로다.
export const LANGUAGES = ["automatic", "korean", "english", "ja", "zh-Hans", "zh-Hant", "de", "fr", "it", "es", "pt-BR", "vi", "id", "th", "hi"];
export const THEMES = ["classic", "navy", "purple", "brown", "ink"];
export const MAP_STYLES = ["standard", "hybrid", "mapLibreNight", "mapLibreContrast", "mapLibreCasual", "mapLibreRPG", "mapLibreInk", "mapLibrePorcelain",
  // ACT1114A07: 카카오 지도(앱에 카카오 키가 없으면 앱이 not_available로 거절한다).
  "kakao",
  // GGL1123A01: 구글 지도(키가 없는 빌드는 앱이 not_available로 거절한다).
  "googleStandard"];
// ACT1114A07: sidebar(시간 사이드바)·vehicles(탈것 모습).
export const DISPLAY_OPTIONS = ["mapPhotos", "mapRoutes", "mapFootprints", "sidebar", "vehicles"];
export const TRIP_STATUSES = ["booked", "planned", "tentative"];

const oneOf = (list) => (v) => list.includes(v);
const int = (min, max) => (v) => Number.isInteger(v) && v >= min && v <= max;
const notBefore = (start, end) => !(isDate(start) && isDate(end) && end < start);
const between = (min, max) => (v) => typeof v === "number" && Number.isFinite(v) && v >= min && v <= max;
// 좌표는 latitude/longitude 또는 lat/lng, 둘이 함께(앱 규격 AIR1110A03).
// 보낸 칸은 모두 본다(N10): latitude와 lat을 함께 보내면 둘 다 맞아야 한다.
const pair = (lat, lng) => (!given(lat) && !given(lng)) || (between(-90, 90)(lat) && between(-180, 180)(lng));
const coordinates = (v) => pair(v.latitude, v.longitude) && pair(v.lat, v.lng);
// 일정의 장소(RMN1114A22): 이름·위도·경도 셋이 함께이거나 셋 다 없다. 좌표는 받기만 하고 돌려주지 않는다.
export const SCHEDULE_PLACE_NAME = 100;
const schedulePlace = (v) => ([v.placeName, v.latitude, v.longitude].some(given)
  ? nonEmpty(v.placeName, SCHEDULE_PLACE_NAME) && between(-90, 90)(v.latitude) && between(-180, 180)(v.longitude) : true);
const plannedSpend = (s) => typeof s === "number" && Number.isFinite(s) && s > 0 && s <= 1e10;

// MARK: 말풍선 (BUB1110A01, REV1110A06 N7)
// 기록을 바꾸지 않고 그 시각에 화랑이 말풍선으로만 보인다. 허용하는 것만 받는 문법 하나를 앱과 같이 쓴다
// (docs/ACTIVITY_RELAY_API.md 4.2). 글자 수는 유니코드 코드 포인트로 센다.
export const BUBBLE_LIMITS = { visible: 80, total: 300, links: 3, label: 20 };
// 보이지 않는 글자: 제어(Cc)·서식(Cf, 방향 바꿈·폭 없는 글자)·줄/문단 구분(Zl·Zp).
const INVISIBLE = /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/gu;
export const stripInvisible = (text) => text.replace(INVISIBLE, "");
const URL_CHARS = "[A-Za-z0-9\\-._~:/?#@!$&*+,;=%]";
// 링크 둘: [이름](https://…) 또는 맨 https://… (scheme은 대소문자 무관). 왼쪽부터 찾는다.
const LINK = new RegExp(`\\[([^\\[\\]<>\\\\]*)\\]\\((https://${URL_CHARS}+)\\)|(?<![A-Za-z0-9+.\\-])(https://${URL_CHARS}+)`, "gi");
const TRAILING = /[.,;:!?]+$/;
const HOST = /^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*\.[a-z]{2,}$/;
// 링크 밖에 남은 `글자들:` + 공백 아닌 글자는 다른 scheme으로 본다(tel:1, http://, taptionplan:x, 못 읽은 https:).
const SCHEME = /(?<![A-Za-z0-9+.\-])[A-Za-z][A-Za-z0-9+.\-]*:(?=\S)/;
const FORBIDDEN = /[\[\]<>\\]/;
// 이름이 주소처럼 보이면 안 된다: `://`, `www.`, 글자·숫자 + 점 + 영문 2자 이상(apple.com).
const LABEL_LOOKS_LIKE_URL = /:\/\/|www[.．。｡]|[\p{L}\p{N}][.．。｡][A-Za-z]{2,}/iu;
const codePoints = (text) => [...text].length;

// https 주소 하나를 확인하고 정규화한 href를 준다. 틀리면 null.
// 호스트는 ASCII 도메인만(퓨니코드 xn--·IP·userinfo(@) 없음), 포트는 숫자, %는 16진수 두 자리와 함께.
export function bubbleUrl(text) {
  const rest = text.slice("https://".length);
  const authority = rest.split(/[/?#]/, 1)[0].toLowerCase();
  const [host, port, ...extra] = authority.split(":");
  if (extra.length || (port !== undefined && !/^\d{1,5}$/.test(port))) return null;
  if (!HOST.test(host) || host.length > 253 || host.split(".").some((label) => label.startsWith("xn--") || label.length > 63)) return null;
  if (/%(?![0-9A-Fa-f]{2})/.test(rest)) return null;
  let url;
  try { url = new URL("https://" + rest); } catch { return null; }
  return url.protocol === "https:" && url.hostname === host && !url.username && !url.password ? url.href : null;
}

const labelOK = (label) => label.trim().length > 0 && codePoints(label) <= BUBBLE_LIMITS.label && !LABEL_LOOKS_LIKE_URL.test(label);

// { text: 다듬고 주소를 정규화한 글 } 또는 { reason }.
export function bubbleText(value) {
  if (typeof value !== "string") return { reason: "text_required" };
  const text = stripInvisible(value).trim();
  if (!text) return { reason: "text_required" };
  if (text.includes("\\")) return { reason: "bad_character" };
  let links = 0;
  let out = "";
  let visible = "";
  let last = 0;
  const plain = (chunk) => { out += chunk; visible += chunk; };
  for (const match of text.matchAll(LINK)) {
    const [whole, label, linked, bare] = match;
    plain(text.slice(last, match.index));
    if (linked) {
      const href = bubbleUrl(linked);
      if (!href) return { reason: "bad_url" };
      if (!labelOK(label)) return { reason: "bad_link_label" };
      out += `[${label}](${href})`;
      visible += label;
      last = match.index + whole.length;
    } else {
      const trimmed = bare.replace(TRAILING, "");
      const href = bubbleUrl(trimmed);
      if (!href) return { reason: "bad_url" };
      out += href;
      last = match.index + trimmed.length;
    }
    links++;
  }
  plain(text.slice(last));
  // 남은 글(이름 포함)에 다른 scheme이나 링크 기호가 있으면 거절한다.
  if (SCHEME.test(visible)) return { reason: /(?<![A-Za-z0-9+.\-])https:/i.test(visible) ? "bad_url" : "url_scheme_not_allowed" };
  if (FORBIDDEN.test(visible)) return { reason: "bad_character" };
  if (links > BUBBLE_LIMITS.links) return { reason: "too_many_links" };
  const count = codePoints(visible.trim());
  if (count < 1) return { reason: "text_required" };
  if (count > BUBBLE_LIMITS.visible || codePoints(out) > BUBBLE_LIMITS.total) return { reason: "text_too_long" };
  return { text: out };
}

// 동작마다 받는 칸. 다른 칸은 큐에 넣기 전에 버린다(finding 14).
// NTR1119A02: addSchedule의 상세분류 id(「대분류.상세」 꼴, 예: activity.performanceMovie).
const scheduleDetailId = (v) => typeof v === "string" && /^[a-z][A-Za-z]{0,29}\.[A-Za-z][A-Za-z0-9.]{0,39}$/.test(v);
// CAL1123A01: addSchedule을 어디에 넣을지. 앱 일정(plan)은 늘 만들고, 나머지는 외부 캘린더에도 넣는다. calendar는 앱이 연결된 쪽(구글 먼저)을 고른다.
export const SCHEDULE_TARGETS = ["plan", "google_calendar", "apple_calendar", "calendar"];

export const COMMAND_FIELDS = {
  addMemo: ["text", "date", "time"],
  // ACT1114A07: categoryId(분류)·important(중요)·parentGoalId(루틴 아래에 두기).
  // RMN1114A22: 일정의 장소(이름+좌표 셋이 함께)·예상 지출(원). 옛 앱은 모르는 칸을 무시한다.
  addSchedule: ["title", "start", "end", "note", "categoryId", "detailId", "important", "parentGoalId", "placeName", "latitude", "longitude", "plannedSpend", "target"],
  updateActivity: ["date", "recordId", "startTime", "title", "categoryId"],
  hideRecord: ["date", "recordId", "startTime"],
  mergeRecords: ["date", "recordIds", "title", "categoryId"],
  updateRecordTime: ["date", "recordId", "start", "end"],
  updateSchedule: ["planId", "date", "startTime", "title", "start", "end", "note", "categoryId", "important", "parentGoalId", "placeName", "latitude", "longitude", "plannedSpend", "clearPlace"],
  deleteSchedule: ["planId", "date", "startTime"],
  // ACT1114A07: date·time으로 메모의 때를 옮긴다(글 없이 때만 옮겨도 된다).
  updateMemo: ["memoId", "text", "date", "time"],
  deleteMemo: ["memoId"],
  addGoal: ["title", "start", "end", "categoryId"],
  updateGoal: ["goalId", "planId", "title", "start", "end", "categoryId"],
  deleteGoal: ["goalId", "planId"],
  addTripStop: ["tripId", "title", "date", "latitude", "longitude", "lat", "lng", "status"],
  updateTripStop: ["stopId", "title", "date", "order", "status"],
  deleteTripStop: ["stopId"],
  setTripItemStatus: ["tripId", "itemId", "status"],
  updateSleep: ["recordId", "start", "end"],
  // ACT1111A01: 앱이 분류하지 못한 시간(하루 기록의 unconfirmed)을 분류로 채우기, 이동 구간(moves의 id)의 수단 고치기.
  classifyUnconfirmed: ["date", "start", "end", "title", "categoryId"],
  setTravelMode: ["date", "moveId", "mode", "line"],
  setBubble: ["date", "start", "end", "text", "kind"],
  // LED1110A01: 가계부 지출·수입. amount는 그 통화의 금액(양수), kind는 expense 기본 | income.
  // ACT1114A07: tripId(여행 가계부)·shareNames(몫을 나누는 사람, "@me"는 나, []는 다 같이, 없으면 나만 — AIF1118A01)·note. 옛 앱은 모르는 칸을 그냥 넘긴다.
  // TRP1214A01: refundOf(여행 지출의 환불로 잇기). 여행 장부의 수입에만. 원래 지출이 맞는지는 앱이 본다.
  // TRP1215A01: paymentMethod(cash|card). TAR1215A02: itemId(여행 일정 연결, tripId 필요).
  addExpense: ["amount", "currency", "title", "category", "date", "time", "kind", "payer", "tripId", "itemId", "shareNames", "note", "refundOf", "paymentMethod"],
  // AIQ1111A01: 앱이 넣은 가계부 기록 고치기·지우기. 고칠 칸이 하나 이상이거나 delete.
  updateExpense: ["entryId", "amount", "currency", "title", "category", "kind", "delete", "tripId", "shareNames", "note", "date", "time", "refundOf", "paymentMethod"],
  // PRL1112A01: 앱이 읽지 못한 결제 문자 형식을 읽는 규칙. pattern은 ICU 정규식, 앱이 sample로 다시 확인한다.
  addPaymentRule: ["name", "pattern", "sample", "kind"],
  // ACX1112A01: 가계부 설정(이 달 예산·내 계좌 이름), 규칙·확인 필요·받은 문자 정리, 화면 열기.
  setBudget: ["amountKRW", "month"],
  addOwnAccount: ["name"],
  removeOwnAccount: ["name"],
  deletePaymentRule: ["ruleId"],
  resolveReview: ["reviewId", "decision"],
  deleteInboxItem: ["inboxId"],
  openScreen: ["screen", "date", "recordView"],
  // ASK1112A01: 앱에서 사용자에게 객관식으로 묻는다. 답은 앱이 `/answers`에 올린다.
  askUser: ["question", "options", "multiSelect"],
  // ACA1112A01: 자주 가는 장소와 분류. 좌표는 받기만 하고 내보내지 않는다.
  addPlace: ["name", "latitude", "longitude", "radius", "autoRecord"],
  updatePlace: ["placeId", "name", "latitude", "longitude", "radius", "autoRecord"],
  deletePlace: ["placeId"],
  addCategory: ["name", "color", "icon"],
  updateCategory: ["categoryId", "name", "color", "icon", "hidden"],
  // ACB1112A01: 여행 만들기·고치기·지우기와 급여·통행료 차종 설정.
  addTrip: ["title", "start", "end", "wishDays", "countryCode", "regionName", "currency"],
  updateTrip: ["tripId", "title", "start", "end", "countryCode", "regionName", "currency"],
  deleteTrip: ["tripId"],
  setSetting: ["setting", "value"],
  // ACD1112A01: 위험한 일은 앱에서 사용자가 승인해야 한다. AI는 요청만 보낸다.
  requestApproval: ["request", "value"],
  // HND1112A01: 앱의 「확인할 것」을 AI가 끝낸다 — 자주 머무는 곳 제안, 내 차 등록, 일정 제목 분류.
  resolvePlaceSuggestion: ["decision", "name", "kind"],
  setCarAudio: ["name", "isMyCar"],
  setCalendarTitleDetail: ["title", "detailId"],
  // TBG1112A01: 여행 예산(원). 0이면 예산 없이 쓰고 끝난 뒤 정산한다.
  setTripBudget: ["tripId", "budgetKRW"],
  setLanguage: ["language"],
  setTheme: ["theme"],
  setMapStyle: ["mapStyle"],
  setDisplayOption: ["option", "enabled"],
};
// 등록부(actions.js)의 동작을 더한다(AIX1114A01).
for (const name of registry.names()) {
  if (name in COMMAND_FIELDS) throw new Error("action defined twice: " + name);
  COMMAND_FIELDS[name] = registry.fields(name);
}
export const ACTIONS = Object.keys(COMMAND_FIELDS);
// ACT1114A07: 화면에서 고를 수 있는 나머지 수단(달리기·자전거·택시·배)도 받는다.
export const TRAVEL_MODES = ["walk", "subway", "bus", "car", "train", "flight", "run", "cycling", "taxi", "ship"];
export const PAYMENT_RULE_KINDS = ["expense", "income", "ignore"];
// ACX1112A01
export const RECORD_VIEWS = ["map", "photos", "expenses", "playback", "video", "refresh"];
export const SCREENS = ["paymentAutomation", "shortcuts", "aiConnection", "ledger", "dataProtection", "settings",
  // ACC1112A01
  "salary", "carAudio", "alarm", "placeBook", "passport", "unconfirmedReview", "travel",
  // ACT1114A07
  "dayCard", "calendarConnect", "categoryAdd", "paymentAlerts", "aiRules"];
export const REVIEW_DECISIONS = ["add", "discard"];
export const BUDGET_MAX_KRW = 1e12;
const UUID = /^[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$/;
const uuid = (v) => typeof v === "string" && UUID.test(v);
const MONTH = /^\d{4}-(0[1-9]|1[0-2])$/;
const isMonth = (v) => typeof v === "string" && MONTH.test(v);
// 내 계좌 이름: 다듬어 2~30자이고 번호처럼 보이는 숫자 덩어리가 없어야 한다(앱 규칙과 같다).
const accountName = (v) => nonEmpty(v, 30) && v.trim().length >= 2 && !/\d[\d -]{7,}\d/.test(v);
export const EXPENSE_CATEGORIES = ["food", "cafe", "transport", "shopping", "living", "health", "culture", "travel", "lodging", "education", "gift", "salary", "other"];

// ASK1112A01: 질문 1~200자, 보기 2~4개(1~60자, 서로 다름). 앱이 「직접 입력」을 늘 덧붙인다.
export const QUESTION_LIMITS = { question: 200, option: 60, minOptions: 2, maxOptions: 4, text: 200, answers: 20 };
const DETAIL_ID = /^(none|[a-z][A-Za-z]{0,29}\.[A-Za-z][A-Za-z0-9.]{0,39})$/;
const lengthIn = (v, max) => typeof v === "string" && codePoints(v.trim()) >= 1 && codePoints(v) <= max;
const questionText = (v) => lengthIn(v, QUESTION_LIMITS.question);
const answerOptions = (v) => Array.isArray(v) && v.length >= QUESTION_LIMITS.minOptions && v.length <= QUESTION_LIMITS.maxOptions
  && v.every((o) => lengthIn(o, QUESTION_LIMITS.option)) && new Set(v.map((o) => o.trim())).size === v.length;

// 앱이 올리는 질문과 답 목록. 통째로 바꿔 쓴다. status: waiting(아직 답 없음) | answered | skipped.
export const ANSWER_STATUSES = ["waiting", "answered", "skipped"];
const isoInstant = (v) => typeof v === "string" && v.length <= 40 && !Number.isNaN(Date.parse(v));
export function isAnswerList(value) {
  return value?.format === "bokki-answers" && value?.version === 1 && Array.isArray(value?.answers)
    && value.answers.length >= 1 && value.answers.length <= QUESTION_LIMITS.answers
    && new Set(value.answers.map((a) => a?.id)).size === value.answers.length
    && value.answers.every((a) => a && commandID(a.id) && questionText(a.question) && ANSWER_STATUSES.includes(a.status)
      && optional(a.choices, (c) => Array.isArray(c) && c.length <= QUESTION_LIMITS.maxOptions && c.every((o) => lengthIn(o, QUESTION_LIMITS.option)))
      && optional(a.text, (t) => lengthIn(t, QUESTION_LIMITS.text)) && optional(a.askedAt, isoInstant) && optional(a.answeredAt, isoInstant)
      && (a.status !== "answered" || (a.choices?.length ?? 0) > 0 || given(a.text)));
}
export const cleanAnswers = (value) => value.answers.map(({ id, question, status, choices, text, askedAt, answeredAt }) => ({
  id, question, status, ...(status === "answered" && choices?.length ? { choices } : {}), ...(status === "answered" && given(text) ? { text } : {}),
  ...(given(askedAt) ? { askedAt } : {}), ...(given(answeredAt) ? { answeredAt } : {}),
}));

// ACA1112A01: 장소 이름 1~40자·반경 30~500m, 분류 이름 1~20자·색 #RRGGBB·아이콘은 앱의 CategoryIcon 이름.
export const PLACE_LIMITS = { name: 40, category: 20, minRadius: 30, maxRadius: 500, places: 100, categories: 100 };
export const PLACE_KINDS = ["home", "school", "academy", "company", "hobby", "exercise", "restaurant", "custom"];
export const CATEGORY_ICONS = ["briefcase", "building", "book", "graduation", "target", "award", "stroller", "family", "shield", "health", "exercise",
  "sleep", "performance", "music", "travel", "location", "photo", "home", "meal", "cafe", "pet", "shopping", "nature", "calendar", "event", "memo",
  "movement", "activity", "relationship", "work", "community", "student", "exam", "military", "athlete", "pregnancy", "caregiver", "government", "food"];
const isBoolean = (v) => typeof v === "boolean";
const placeRadius = (v) => typeof v === "number" && Number.isFinite(v) && v >= PLACE_LIMITS.minRadius && v <= PLACE_LIMITS.maxRadius;
const hexColor = (v) => typeof v === "string" && /^#[0-9A-Fa-f]{6}$/.test(v);

// ACB1112A01: 여행 이름 1~60자, 날짜 없는 여행은 1~60일. 설정은 이 표의 이름만 받는다(값의 형과 범위).
export const TRIP_LIMITS = { title: 60, region: 40, wishDays: 60, trips: 100 };
const amountUpTo = (max) => (v) => typeof v === "number" && Number.isFinite(v) && v >= 0 && v <= max;
export const TOLL_VEHICLES = ["standard", "compact", "electric", "class2", "class3", "class4", "class5"];
export const SALARY_MODES = ["salary", "hourly"];
export const HOURLY_TAXES = ["threePointThree", "fourInsurance", "none"];
export const CATS = ["white", "calico", "mackerel"];
// MCH1123A04: 미니 채팅 답이 길어도 받는다(예전 300자).
export const TASK_RESULT_LIMIT = 2000;
export const TRANSIT_RIDERS = ["adult", "teen", "child", "senior"];
export const WATCH_PROFILES = ["off", "batterySaver", "balanced", "accuracy"];
export const SETTINGS = {
  tollVehicle: oneOf(TOLL_VEHICLES),
  salaryMode: oneOf(SALARY_MODES),
  annualPay: amountUpTo(1e11),
  monthlyPay: amountUpTo(1e10),
  payIsNet: isBoolean,
  showsNetPay: isBoolean,
  hourlyPay: amountUpTo(1e7),
  hourlyPayIsNet: isBoolean,
  hourlyTax: oneOf(HOURLY_TAXES),
  weeklyHolidayPay: isBoolean,
  // ACC1112A01: 앱 자료 쪽 설정. 알림은 끄기만(켜기는 iOS 권한 창이 필요해 사용자가 한다).
  reduceMotion: isBoolean,
  weather: isBoolean,
  weatherSidebar: isBoolean,
  gpsIntervalSeconds: (v) => Number.isInteger(v) && v >= 30 && v <= 1800 && v % 30 === 0,
  cat: oneOf(CATS),
  notifications: (v) => v === false,
  // ACT1114A07: 지도에 보일 메모.
  memoDisplay: oneOf(["all", "located", "hidden"]),
  // ACT1114A09: 보폭(cm), Watch 수집 단계, 위치 수집·사진은 끄기만(켜기는 iOS 권한 창이 필요하다).
  strideCentimeters: (v) => Number.isInteger(v) && v >= 30 && v <= 150,
  watchAcceleration: oneOf(WATCH_PROFILES),
  watchDataSync: oneOf(WATCH_PROFILES),
  location: (v) => v === false,
  photos: (v) => v === false,
  // TRF1123A01: 대중교통 요금 대상(성인·청소년·어린이·경로우대).
  transitRider: oneOf(TRANSIT_RIDERS),
};
export const SETTING_NAMES = Object.keys(SETTINGS);
// ACD1112A01: 승인 요청 종류. 값이 있는 것은 그 값만, 없는 것은 값을 받지 않는다.
const noValue = (v) => !given(v);
export const APPROVALS = {
  shareLevel: oneOf(["off", "summary", "visits"]),
  retentionDays: (v) => RETENTION_DAYS.has(v),
  healthOff: noValue,
  eraseAllData: noValue,
  backup: noValue,
  restore: noValue,
  changePin: noValue,
};
export const APPROVAL_NAMES = Object.keys(APPROVALS);

// GEM1208A01: Gemini는 type 없는 칸을 받지 않아 setSetting·requestApproval의 value를 글(string)로 알린다.
// 글로 온 "true"·"false"·숫자가 원래 값으로는 맞지 않을 때만 불리언·수로 바꾼다(다른 AI가 보내는 값은 그대로).
export function typedCommandValue(value) {
  const check = value?.action === "setSetting" ? SETTINGS[value.setting]
    : value?.action === "requestApproval" ? APPROVALS[value.request] : null;
  if (typeof check !== "function" || typeof value.value !== "string" || check(value.value)) return value;
  const text = value.value.trim();
  const typed = text === "true" ? true : text === "false" ? false
    : /^-?\d+(\.\d+)?$/.test(text) ? Number(text) : undefined;
  return typed !== undefined && check(typed) ? { ...value, value: typed } : value;
}

// 알려진 칸만 남긴 명령. 동작을 모르면 null.
export function cleanCommand(value) {
  const fields = COMMAND_FIELDS[value?.action];
  if (!fields) return null;
  const out = { format: value.format, version: value.version, id: value.id, action: value.action };
  for (const name of fields) if (value[name] !== undefined) out[name] = value[name];
  // 어느 AI 일 때문에 보낸 명령인지(AIX1114A01 P2). 모양이 맞을 때만 남긴다.
  if (commandID(value.taskId)) out.taskId = value.taskId;
  if (out.action === "setBubble") out.text = bubbleText(out.text).text;
  return out;
}

// 필수·선택 칸의 거절 이유(422 본문). 값 자체는 오류 응답에 넣지 않는다.
const requiredField = (v, name, check) => !given(v[name]) ? `missing_field:${name}` : !check(v[name]) ? `bad_field:${name}` : undefined;
const optionalField = (v, name, check) => !optional(v[name], check) ? `bad_field:${name}` : undefined;
const badCombination = (condition, fields) => condition ? undefined : `invalid_field_combination${fields ? `:${fields}` : ""}`;
const recordTargetReason = (v) => requiredField(v, "date", isDate) || optionalField(v, "recordId", targetID)
  || optionalField(v, "startTime", isTime) || badCombination(given(v.recordId) || given(v.startTime), "recordId,startTime");
const planTargetReason = (v) => given(v.planId)
  ? requiredField(v, "planId", targetID) || optionalField(v, "date", isDate) || optionalField(v, "startTime", isTime)
  : requiredField(v, "date", isDate) || requiredField(v, "startTime", isTime);
const goalTargetReason = (v) => optionalField(v, "goalId", targetID) || optionalField(v, "planId", targetID)
  || badCombination(given(v.goalId) || given(v.planId), "goalId,planId");
const expenseAmount = (a) => typeof a === "number" && Number.isFinite(a) && a > 0 && a <= 1e10;
const currencyCode = (c) => /^[A-Z]{3}$/.test(c);
const tripCurrency = (c) => typeof c === "string" && currencyCode(c);
const countryCode = (c) => typeof c === "string" && /^[A-Z]{2}$/.test(c);
const expenseKind = oneOf(["expense", "income"]);
const budgetAmount = amountUpTo(BUDGET_MAX_KRW);

export function commandReason(v) {
  if (!commandID(v?.id)) return "bad_id";
  if (v.format !== "bokki-command") return "bad_format";
  if (v.version !== 1) return "bad_version";
  if (typeof v.action !== "string" || !ACTIONS.includes(v.action)) {
    const camel = typeof v.action === "string" ? v.action.replace(/_([a-z])/g, (_, c) => c.toUpperCase()) : "";
    return ACTIONS.includes(camel) ? `unknown_action:use_${camel}` : "unknown_action";
  }
  const spec = registry.spec(v.action);
  if (spec) {
    for (const [name, field] of Object.entries(spec.fields)) {
      const reason = field.required ? requiredField(v, name, field.check) : optionalField(v, name, field.check);
      if (reason) return reason;
    }
    return badCombination(!spec.check || spec.check(v) === true);
  }
  const required = (name, check) => requiredField(v, name, check);
  const optional = (name, check) => optionalField(v, name, check);
  switch (v.action) {
    case "addMemo":
      return required("text", title(MEMO_CHARS)) || optional("date", isDate) || optional("time", isTime);
    case "addExpense":
      return required("amount", expenseAmount) || optional("currency", currencyCode) || required("title", title(60))
        || optional("category", oneOf(EXPENSE_CATEGORIES)) || optional("kind", expenseKind)
        || optional("payer", title(30)) || optional("date", isDate) || optional("time", isTime)
        || optional("tripId", targetID) || optional("itemId", (id) => targetID(id) && given(v.tripId))
        || optional("shareNames", shareNames(0)) || optional("note", title(200))
        // 환불 연결은 여행 장부의 수입에만(앱과 같은 규칙).
        || optional("refundOf", (r) => uuid(r) && v.kind === "income" && given(v.tripId))
        || optional("paymentMethod", oneOf(PAYMENT_METHODS));
    case "updateExpense":
      return required("entryId", targetID) || optional("amount", expenseAmount)
        || optional("currency", currencyCode) || optional("title", title(60))
        || optional("category", oneOf(EXPENSE_CATEGORIES)) || optional("kind", expenseKind)
        || optional("delete", (d) => d === true)
        // tripId "none"은 일상 가계부로 돌리고, shareNames []는 「다 같이」로 돌린다.
        || optional("tripId", targetID) || optional("itemId", (id) => targetID(id) && given(v.tripId))
        || optional("shareNames", shareNames(0)) || optional("note", title(200))
        || optional("date", isDate) || optional("time", isTime)
        || optional("refundOf", (r) => r === "none" || uuid(r))
        || optional("paymentMethod", oneOf(PAYMENT_METHODS))
        || badCombination(v.delete === true || EXPENSE_CHANGES.some((k) => given(v[k])));
    case "addSchedule":
      return required("title", title(200)) || required("start", isInstant)
        || optional("end", (e) => isInstant(e) && Date.parse(e) > Date.parse(v.start)) || optional("note", note)
        || optional("categoryId", targetID) || optional("detailId", scheduleDetailId) || optional("important", isBoolean) || optional("parentGoalId", uuid)
        || badCombination(schedulePlace(v), "placeName,latitude,longitude") || optional("plannedSpend", plannedSpend) || optional("target", oneOf(SCHEDULE_TARGETS));
    case "updateActivity":
      return recordTargetReason(v) || optional("title", title(100)) || optional("categoryId", targetID)
        || badCombination(given(v.title) || given(v.categoryId), "title,categoryId");
    case "hideRecord":
      return recordTargetReason(v);
    case "mergeRecords":
      return required("date", isDate) || required("recordIds", (ids) => distinctIDs(ids, 2, 20))
        || optional("title", title(100)) || optional("categoryId", targetID);
    case "updateRecordTime":
      return required("date", isDate) || required("recordId", targetID) || optional("start", isTime) || optional("end", isTime)
        || badCombination((given(v.start) || given(v.end)) && !(given(v.start) && v.start === v.end), "start,end");
    case "updateSchedule":
      return planTargetReason(v) || optional("title", title(200)) || optional("start", isClock) || optional("end", isClock)
        || optional("note", note)
        // 빈 메모 글은 앱이 바꿀 것으로 보지 않는다(AIF1118A01).
        || badCombination([v.title, v.start, v.end, nonEmpty(v.note, 1000) ? v.note : undefined, v.categoryId, v.important, v.parentGoalId, v.placeName, v.plannedSpend, v.clearPlace].some(given))
        || badCombination(schedulePlace(v), "placeName,latitude,longitude") || optional("plannedSpend", plannedSpend) || optional("clearPlace", (c) => c === true && !given(v.placeName))
        // parentGoalId "none"은 루틴에서 떼어 낸다.
        || optional("categoryId", targetID) || optional("important", isBoolean) || optional("parentGoalId", (p) => p === "none" || uuid(p))
        || badCombination(!(isInstant(v.start) && isInstant(v.end) && Date.parse(v.end) <= Date.parse(v.start)), "start,end");
    case "deleteSchedule":
      return planTargetReason(v);
    case "updateMemo":
      return required("memoId", targetID) || optional("text", title(MEMO_CHARS)) || optional("date", isDate) || optional("time", isTime)
        || badCombination([v.text, v.date, v.time].some(given));
    case "deleteMemo":
      return required("memoId", targetID);
    // 목표 = 상위 계획(AIR1110A03). 날짜는 YYYY-MM-DD, end는 선택.
    case "addGoal":
      return required("title", title(200)) || required("start", isDate) || optional("end", isDate) || badCombination(notBefore(v.start, v.end), "start,end")
        || optional("categoryId", targetID);
    case "updateGoal":
      return goalTargetReason(v) || optional("title", title(200)) || optional("start", isDate) || optional("end", isDate)
        || optional("categoryId", targetID) || badCombination([v.title, v.start, v.end, v.categoryId].some(given) && notBefore(v.start, v.end));
    case "deleteGoal":
      return goalTargetReason(v);
    case "addTripStop":
      return required("title", title(200)) || required("date", isDate) || optional("tripId", targetID) || badCombination(coordinates(v), "latitude,longitude,lat,lng")
        || optional("status", oneOf(TRIP_STATUSES));
    case "updateTripStop":
      return required("stopId", targetID) || optional("title", title(200)) || optional("date", isDate) || optional("order", int(0, 999))
        || optional("status", oneOf(TRIP_STATUSES)) || badCombination([v.title, v.date, v.order, v.status].some(given));
    case "deleteTripStop":
      return required("stopId", targetID);
    case "setTripItemStatus":
      return required("tripId", targetID) || required("itemId", targetID) || required("status", oneOf(TRIP_STATUSES));
    case "updateSleep":
      return required("recordId", targetID) || optional("start", isClock) || optional("end", isClock)
        || badCombination((given(v.start) || given(v.end)) && !(given(v.start) && v.start === v.end)
          && !(isInstant(v.start) && isInstant(v.end) && Date.parse(v.end) <= Date.parse(v.start)), "start,end");
    case "classifyUnconfirmed":
      return required("date", isDate) || required("start", isTime) || required("end", isTime) || badCombination(v.end > v.start, "start,end")
        || required("categoryId", targetID) || optional("title", title(100));
    case "setTravelMode":
      return required("date", isDate) || required("moveId", targetID) || required("mode", oneOf(TRAVEL_MODES)) || optional("line", title(20));
    case "setBubble": {
      const kind = v.kind ?? "routine";
      if (kind !== "routine" && kind !== "event") return "bad_kind";
      if (!isDate(v.date)) return "bad_time";
      if (given(v.start) || given(v.end) || kind === "routine") {
        if (!isTime(v.start) || !isTime(v.end)) return "bad_time";
        if (v.end <= v.start) return "end_before_start";
      }
      return bubbleText(v.text).reason;
    }
    // 서버는 모양·길이와 겹친 반복(지수 시간)만 본다. 정규식이 sample에 맞는지는 앱이 확인한다.
    case "addPaymentRule":
      return required("name", title(40)) || required("pattern", (p) => nonEmpty(p, 300) && safePattern(p)) || required("sample", title(1000))
        || optional("kind", oneOf(PAYMENT_RULE_KINDS)) || badCombination(v.kind === "ignore" || v.pattern.includes("(?<amount>"), "kind,pattern");
    case "setBudget":
      return required("amountKRW", budgetAmount) || optional("month", isMonth);
    case "addOwnAccount":
    case "removeOwnAccount":
      return required("name", accountName);
    case "deletePaymentRule":
      return required("ruleId", uuid);
    case "resolveReview":
      return required("reviewId", uuid) || required("decision", oneOf(REVIEW_DECISIONS));
    case "deleteInboxItem":
      return required("inboxId", uuid);
    case "openScreen":
      return required("screen", oneOf(SCREENS)) || badCombination((v.date === undefined && v.recordView === undefined) ||
        (v.screen === "dayCard" && isDate(v.date) && oneOf(RECORD_VIEWS)(v.recordView)));
    case "addPlace":
      return required("name", (n) => lengthIn(n, PLACE_LIMITS.name)) || badCombination(pair(v.latitude, v.longitude), "latitude,longitude")
        || optional("radius", placeRadius) || optional("autoRecord", isBoolean);
    case "updatePlace":
      return required("placeId", uuid) || optional("name", (n) => lengthIn(n, PLACE_LIMITS.name)) || badCombination(pair(v.latitude, v.longitude), "latitude,longitude")
        || optional("radius", placeRadius) || optional("autoRecord", isBoolean) || badCombination([v.name, v.latitude, v.radius, v.autoRecord].some(given));
    case "deletePlace":
      return required("placeId", uuid);
    case "addCategory":
      return required("name", (n) => lengthIn(n, PLACE_LIMITS.category)) || required("color", hexColor) || optional("icon", oneOf(CATEGORY_ICONS));
    case "updateCategory":
      return required("categoryId", targetID) || optional("name", (n) => lengthIn(n, PLACE_LIMITS.category)) || optional("color", hexColor)
        || optional("icon", oneOf(CATEGORY_ICONS)) || optional("hidden", isBoolean) || badCombination([v.name, v.color, v.icon, v.hidden].some(given));
    case "addTrip":
      return required("title", (t) => lengthIn(t, TRIP_LIMITS.title)) || optional("countryCode", countryCode)
        || optional("regionName", (r) => lengthIn(r, TRIP_LIMITS.region)) || optional("currency", tripCurrency)
        || (given(v.wishDays)
          ? required("wishDays", int(1, TRIP_LIMITS.wishDays)) || badCombination(!given(v.start) && !given(v.end), "wishDays,start,end")
          : required("start", isDate) || optional("end", isDate) || badCombination(notBefore(v.start, v.end), "start,end"));
    case "updateTrip":
      return required("tripId", targetID) || optional("title", (t) => lengthIn(t, TRIP_LIMITS.title)) || optional("start", isDate) || optional("end", isDate)
        || optional("countryCode", countryCode) || optional("regionName", (r) => lengthIn(r, TRIP_LIMITS.region)) || optional("currency", tripCurrency)
        || badCombination(notBefore(v.start, v.end) && [v.title, v.start, v.end, v.countryCode, v.regionName, v.currency].some(given));
    case "deleteTrip":
      return required("tripId", targetID);
    case "setSetting":
      return required("setting", (s) => Object.hasOwn(SETTINGS, s)) || (!SETTINGS[v.setting](v.value) ? "bad_field:value" : undefined);
    case "resolvePlaceSuggestion":
      return required("decision", oneOf(["register", "dismiss"])) || optional("name", (n) => lengthIn(n, PLACE_LIMITS.name)) || optional("kind", oneOf(PLACE_KINDS))
        || badCombination(v.decision === "register" || (!given(v.name) && !given(v.kind)));
    case "setTripBudget":
      return required("tripId", targetID) || required("budgetKRW", budgetAmount);
    case "setCarAudio":
      return required("name", (n) => lengthIn(n, 60)) || required("isMyCar", isBoolean);
    case "setCalendarTitleDetail":
      if (!lengthIn(v.title, 200)) return "bad_title";
      if (typeof v.detailId !== "string") return "bad_detail_id:missing";
      if (!DETAIL_ID.test(v.detailId)) return "bad_detail_id:use_none_or_category.detail";
      return undefined;
    case "requestApproval":
      return required("request", (r) => Object.hasOwn(APPROVALS, r)) || (!APPROVALS[v.request](v.value) ? "bad_field:value" : undefined);
    case "askUser":
      return required("question", questionText) || required("options", answerOptions) || optional("multiSelect", isBoolean);
    case "setLanguage":
      return required("language", oneOf(LANGUAGES));
    case "setTheme":
      return required("theme", oneOf(THEMES));
    case "setMapStyle":
      return required("mapStyle", oneOf(MAP_STYLES));
    case "setDisplayOption":
      return required("option", oneOf(DISPLAY_OPTIONS)) || required("enabled", isBoolean);
    default:
      return "unknown_action";
  }
}

export function isCommand(value) {
  return commandReason(value) === undefined;
}

export function isCommandResults(value) {
  return Array.isArray(value?.results) && value.results.length >= 1 && value.results.length <= RESULT_LIMIT
    && value.results.every((r) => itemID(r?.id) && (r.status === "applied" || r.status === "rejected")
      && optional(r.reason, (v) => typeof v === "string" && v.length <= 300));
}

// AI 확인 목록(AIQ1111A01). 앱이 처리하지 못했거나 불분명한 것을 올리고, AI가 가져가 처리한 뒤 완료·실패를 남긴다.
export const TASK_KINDS = ["payment_text", "receipt_text", "payment_rule", "notification_review", "memo_polish", "route_check", "fare_check", "merge_review", "stay_place", "replan", "mini_chat", "trip_gap", "trip_mismatch", "trip_expense_unlinked", "trip_weather_swap", "other"];
// 특정 연결만 가져가게 할 때의 연결 id(GET /keys의 id, 해시 앞 8자).
export const isTaskTarget = (v) => typeof v === "string" && /^[a-f0-9]{8}$/.test(v);
export const TASK_STATUSES = ["waiting", "processing", "asked", "done", "failed", "expired"];
const contextOK = (v) => !given(v) || (typeof v === "object" && !Array.isArray(v) && JSON.stringify(v).length <= 2000);
export function isTaskUpload(value) {
  return value?.format === "bokki-tasks" && value?.version === 1 && Array.isArray(value?.tasks)
    && value.tasks.length >= 1 && value.tasks.length <= 20
    && new Set(value.tasks.map((t) => t?.id)).size === value.tasks.length
    && value.tasks.every((t) => t && targetID(t.id) && TASK_KINDS.includes(t.kind) && typeof t.text === "string"
      && codePoints(t.text.trim()) >= 1 && codePoints(t.text) <= 2000 && optional(t.date, isDate) && contextOK(t.context)
      && optional(t.target, isTaskTarget));
}
export function isTaskResult(value) {
  return targetID(value?.id) && ["done", "failed"].includes(value?.status)
    && optional(value.result, (v) => typeof v === "string" && codePoints(v) <= TASK_RESULT_LIMIT)
    && optional(value.reason, (v) => typeof v === "string" && codePoints(v) <= 200)
    && optional(value.outcome, isTaskOutcome);
}
// 일의 결과를 앱이 쓸 수 있는 모양으로(AIX1114A01 P2): 그 일로 보낸 명령·바뀐 가계부 기록·만든 규칙,
// 사용자에게 물은 질문(그 명령의 id), 사용자가 봐야 하는지.
const idList = (v) => Array.isArray(v) && v.length <= 20 && v.every((x) => commandID(x));
export function isTaskOutcome(value) {
  return !!value && typeof value === "object" && !Array.isArray(value)
    && optional(value.commandIds, idList) && optional(value.entryIds, idList) && optional(value.ruleIds, idList)
    && optional(value.askedQuestionId, (v) => commandID(v)) && optional(value.needsUser, (v) => typeof v === "boolean");
}
export function cleanTaskOutcome(value) {
  const out = {};
  for (const name of ["commandIds", "entryIds", "ruleIds"]) if (given(value?.[name]) && value[name].length) out[name] = value[name];
  if (given(value?.askedQuestionId)) out.askedQuestionId = value.askedQuestionId;
  if (value?.needsUser === true) out.needsUser = true;
  return Object.keys(out).length ? out : undefined;
}

// 앱 상태(ACX1112A01). 앱이 통째로 올리고 AI는 읽기만 한다: 설정, 가계부(이 달 합계·예산·최근 기록), 확인 필요,
// 받은 결제 문자(번호는 앱이 가린다), 결제 문자 규칙. 서버는 모양·개수만 보고 알려진 칸만 잠가 둔다.
export const APP_STATE_FIELDS = ["updatedAt", "timeZone", "settings", "ledger", "review", "inbox", "rules", "places", "categories", "trips", "placeSuggestion", "carAudio",
  // ACT1114A07: 답을 기다리는 탑승 후보(역·정류장 이름과 시각, 좌표 없음).
  "boarding",
  // TAR1204A01: 여행별 전체 계획(일정·수단·계획 금액·계획 대비 실제). get_trip이 하나씩 내준다. 좌표는 담지 않는다.
  "tripPlans"];
export const APP_STATE_LIMITS = { entries: 200, review: 50, inbox: 30, rules: 20, tripPlans: 12, tripPlanItems: 300 };
const plainObject = (v) => !!v && typeof v === "object" && !Array.isArray(v);
const objectList = (v, max) => Array.isArray(v) && v.length <= max && v.every(plainObject);
export function isAppState(value) {
  return value?.format === "bokki-app" && value?.version === 1 && RETENTION_DAYS.has(value?.retentionDays)
    && plainObject(value.settings)
    && optional(value.updatedAt, isInstant) && optional(value.timeZone, (z) => nonEmpty(z, 40))
    && optional(value.ledger, (l) => plainObject(l) && optional(l.entries, (e) => objectList(e, APP_STATE_LIMITS.entries)))
    && optional(value.review, (l) => objectList(l, APP_STATE_LIMITS.review))
    && optional(value.inbox, (l) => objectList(l, APP_STATE_LIMITS.inbox))
    && optional(value.rules, (l) => objectList(l, APP_STATE_LIMITS.rules))
    && optional(value.places, (l) => objectList(l, PLACE_LIMITS.places)) && optional(value.categories, (l) => objectList(l, PLACE_LIMITS.categories))
    && optional(value.trips, (l) => objectList(l, TRIP_LIMITS.trips))
    && optional(value.placeSuggestion, plainObject) && optional(value.carAudio, plainObject)
    && optional(value.boarding, (l) => objectList(l, 20))
    && optional(value.tripPlans, (l) => objectList(l, APP_STATE_LIMITS.tripPlans)
      && l.every((plan) => nonEmpty(plan.tripId, 100) && optional(plan.items, (i) => objectList(i, APP_STATE_LIMITS.tripPlanItems))));
}
export function cleanAppState(value) {
  const out = { format: "bokki-app", version: 1 };
  for (const name of APP_STATE_FIELDS) if (given(value[name])) out[name] = value[name];
  return out;
}
