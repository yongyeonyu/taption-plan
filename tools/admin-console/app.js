// ADM1120A01 운영 페이지 화면. 서버가 준 값은 모두 textContent로만 넣는다(innerHTML 없음).
const TOKEN = document.querySelector('meta[name="admin-token"]').content;
const $ = (id) => document.getElementById(id);

async function api(method, path, body) {
  const response = await fetch(path, {
    method, headers: { "x-admin-token": TOKEN, ...(body ? { "content-type": "application/json" } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error((data.errors ?? [data.error ?? `HTTP ${response.status}`]).join("\n"));
  return data;
}

function el(tag, props = {}, ...children) {
  const node = document.createElement(tag);
  for (const [key, value] of Object.entries(props)) {
    if (key === "class") node.className = value;
    else if (key.startsWith("on")) node.addEventListener(key.slice(2), value);
    else node[key] = value;
  }
  for (const child of children.flat()) if (child !== null && child !== undefined && child !== false) node.append(child);
  return node;
}

function confirmDialog(text, yesLabel = "올리기") {
  return new Promise((resolve) => {
    $("confirmText").textContent = text;
    $("confirm").querySelector('button[value="yes"]').textContent = yesLabel;
    const dialog = $("confirm");
    dialog.returnValue = "";
    dialog.addEventListener("close", () => resolve(dialog.returnValue === "yes"), { once: true });
    dialog.showModal();
  });
}

function fail(error) { alert(error.message); refreshState(); }

// ---- 탭 ----
for (const tab of document.querySelectorAll(".tab")) {
  tab.addEventListener("click", () => {
    for (const other of document.querySelectorAll(".tab")) other.classList.toggle("on", other === tab);
    for (const id of ["notices", "packs", "tripPacks", "reset", "keys", "credits", "usage", "status", "ai", "settings"]) $(id).hidden = id !== tab.dataset.tab;
    if (tab.dataset.tab === "packs") loadPacks();
    if (tab.dataset.tab === "reset") loadReset();
    if (tab.dataset.tab === "status") loadMerchants();
    if (tab.dataset.tab === "ai") loadAI();
    if (tab.dataset.tab === "keys" || tab.dataset.tab === "settings") loadKeys();
    usageRefresher.sync();
    creditsRefresher.sync();
  });
}

// ---- API 사용량(API1124A01): 읽기 전용. 그릴 내용은 usage-view.js(UsageView)가 만든다 ----
let latestUsage = null; // 「API 키」 탭의 「오늘 쓴 수」도 같은 응답에서 읽는다

function usageBar(bar) {
  if (!bar) return null;
  const track = el("div", { class: `bar ${bar.level}` }, el("div", { class: "fill" }));
  track.setAttribute("role", "progressbar");
  track.setAttribute("aria-label", bar.label);
  track.setAttribute("aria-valuenow", String(bar.now));
  track.setAttribute("aria-valuemin", String(bar.min));
  track.setAttribute("aria-valuemax", String(bar.max));
  track.firstChild.style.width = `${bar.percent}%`;
  return track;
}

function usageCard(row) {
  const card = UsageView.cardModel(row);
  return el("div", { class: `usagecard st-${card.badge.level}` },
    el("div", { class: "row between top" },
      el("div", {}, el("b", { textContent: card.title }), el("div", { class: "muted small", textContent: `${card.provider}${card.source ? ` · ${card.source}` : ""}` })),
      el("div", { class: "right" },
        el("span", { class: `badge ${card.badge.level}`, textContent: card.badge.text }),
        card.extraBadge ? el("span", { class: "badge lock", textContent: card.extraBadge }) : null,
        card.configuredText ? el("div", { class: "muted small", textContent: card.configuredText }) : null)),
    el("div", { class: "big", textContent: card.usageText }),
    usageBar(card.bar),
    card.remainingText ? el("div", { textContent: card.remainingText }) : null,
    card.totalText ? el("div", { class: "muted", textContent: card.totalText }) : null,
    card.parts.length ? el("ul", { class: "parts" }, card.parts.map((part) => el("li", {}, el("span", { class: "muted", textContent: `${part.label}: ` }), part.text, usageBar(part.bar)))) : null,
    card.note ? el("div", { class: "muted small", textContent: card.note }) : null,
    el("div", { class: "muted small", textContent: card.where }));
}

async function loadUsage(fresh = false) {
  const message = $("usageMessage");
  try {
    const result = await api("GET", `/api/api-usage${fresh ? "?fresh=1" : ""}`);
    latestUsage = result;
    if (!result.ok) {
      // 실패하면 이 자리에 이유만 적는다. 다른 탭은 그대로 동작한다.
      message.hidden = false; message.textContent = result.message;
      $("usageSummary").textContent = ""; $("usageFetched").textContent = ""; $("usageCards").replaceChildren();
      return;
    }
    message.hidden = true;
    $("usageSummary").textContent = UsageView.summary(result.rows).text;
    $("usageFetched").textContent = result.fetchedAt ? `${result.day} · ${seenAt(result.fetchedAt)} 읽음` : "";
    $("usageCards").replaceChildren(...result.rows.map(usageCard));
  } catch (error) { message.hidden = false; message.textContent = error.message; }
}
// 탭이 보이고 창이 활성일 때만 60초마다 다시 읽는다.
const usageRefresher = UsageView.createRefresher({ load: () => loadUsage(), isVisible: () => !$("usage").hidden && document.visibilityState === "visible" && document.hasFocus() });
document.addEventListener("visibilitychange", () => usageRefresher.sync());
window.addEventListener("focus", () => usageRefresher.sync());
window.addEventListener("blur", () => usageRefresher.sync());
$("reloadUsage").addEventListener("click", () => loadUsage(true));

// ---- 크레딧·사용량(CRD1128A01 1-4·2-1~2-4). 그릴 내용은 credits-view.js(CreditsView)가 만든다 ----
let latestCredits = null;
let latestCreditConfig = null;

function creditCard(card) {
  const view = CreditsView.cardModel(card);
  return el("div", { class: `usagecard st-${view.badge.level}` },
    el("div", { class: "row between top" },
      el("div", {}, el("b", { textContent: view.title }), el("div", { class: "muted small", textContent: view.service })),
      el("span", { class: `badge ${view.badge.level}`, textContent: view.badge.text })),
    el("div", { class: "big", textContent: view.remainingText }),
    view.estimateText ? el("div", { textContent: view.estimateText }) : null,
    view.driftText ? el("div", { class: "muted", textContent: view.driftText }) : null,
    view.forecastText ? el("div", { class: "muted", textContent: view.forecastText }) : null,
    view.flagsText ? el("div", { class: "muted small", textContent: view.flagsText }) : null,
    el("ul", { class: "parts" }, view.grants.map((g) => el("li", {},
      el("div", {}, el("b", { textContent: g.title }), " ", el("span", { class: `badge ${g.badge.level}`, textContent: g.badge.text })),
      el("div", { class: "muted small", textContent: g.amountText }),
      el("div", { textContent: g.measuredText }),
      el("div", { class: "muted small", textContent: `${g.percentText} · ${g.expiryText} · ${g.zeroLockText}` })))));
}

async function loadCredits() {
  const message = $("creditsMessage");
  try {
    const result = await api("GET", "/api/credits");
    latestCredits = result;
    if (!result.ok) {
      message.hidden = false; message.textContent = result.message;
      for (const id of ["creditsSummary", "creditsState", "creditsFetched"]) $(id).textContent = "";
      for (const id of ["creditsBar", "creditsAlerts", "creditsCards", "creditsTimeline"]) $(id).replaceChildren();
      return;
    }
    message.hidden = true;
    const summary = CreditsView.summaryModel(result.ai);
    $("creditsSummary").textContent = summary.text;
    $("creditsState").textContent = summary.stateText;
    $("creditsBar").replaceChildren(...[usageBar(summary.bar)].filter(Boolean));
    $("creditsFetched").textContent = result.fetchedAt ? `${seenAt(result.fetchedAt)} 읽음${result.snapshotRef ? ` · ${result.snapshotRef}` : ""}` : "";
    const sug = CreditsView.suggestionModel(result.suggestion);
    $("creditsSuggestion").hidden = !sug.text;
    $("creditsSuggestionText").textContent = sug.text ?? "";
    $("applySuggestion").hidden = !sug.available;
    $("applySuggestion").dataset.amount = sug.available ? String(sug.amount) : "";
    const alerts = (result.alerts ?? []).map(CreditsView.alertModel);
    $("creditsAlerts").replaceChildren(...(alerts.length ? alerts.map((a) => el("li", {}, a.text, " ", el("button", { textContent: "확인", onclick: () => ackCredit(a.ack) })))
      : [el("li", { class: "muted", textContent: result.alerts === null ? "경고 표가 아직 없습니다." : "없음" })]));
    $("creditsCards").replaceChildren(...(result.cards ?? []).map(creditCard));
    if (result.cards !== null && !result.cards.length) $("creditsCards").replaceChildren(el("p", { class: "muted", textContent: "등록한 크레딧이 없습니다. 아래 「크레딧 등록·고치기」에서 넣으세요." }));
    $("creditsTimeline").replaceChildren(...CreditsView.timelineModel(result.timeline).map((t) => el("li", { class: t.soon ? "soon" : "" }, el("b", { textContent: t.grantId }), ` ${t.text} · ${t.zeroLockText}`)));
    const grants = (result.cards ?? []).flatMap((c) => c.grants ?? []);
    $("snapshotGrant").replaceChildren(...grants.map((g) => el("option", { value: g.id, textContent: `${g.label} (${g.unit})` })));
    await loadCreditLevers();
  } catch (error) { message.hidden = false; message.textContent = error.message; }
}

async function loadCreditLevers() {
  try {
    const res = await api("GET", "/api/ai/config");
    if (!res.ok || !res.config) return;
    latestCreditConfig = res.config;
    const form = $("creditLevers");
    for (const name of CreditsView.CREDIT_LEVER_KEYS) {
      const input = form.elements.namedItem(name);
      if (!input) continue;
      if (input.type === "checkbox") input.checked = res.config[name] === true;
      else input.value = res.config[name] === null || res.config[name] === undefined ? "" : String(res.config[name]);
    }
  } catch { /* 레버 읽기 실패는 카드 표시를 막지 않는다 */ }
}

function readCreditLeverForm() {
  const form = $("creditLevers");
  const values = {};
  for (const name of CreditsView.CREDIT_LEVER_KEYS) {
    const input = form.elements.namedItem(name);
    if (!input) continue;
    values[name] = input.type === "checkbox" ? input.checked : input.value;
  }
  return CreditsView.leverFromForm(values, latestCreditConfig ?? {});
}

async function saveCreditLevers() {
  const read = readCreditLeverForm();
  if (read.error) { $("creditLeverStatus").textContent = read.error; return; }
  if (!read.changes.length) { $("creditLeverStatus").textContent = "바뀐 값이 없습니다."; return; }
  if (!(await confirmDialog(CreditsView.leverConfirmText(read.changes), "저장"))) return;
  try {
    await api("POST", "/api/ai/config", { patch: read.patch });
    $("creditLeverStatus").textContent = "저장했습니다.";
    await loadCredits();
  } catch (error) { $("creditLeverStatus").textContent = error.message; }
}

$("saveCreditLevers").addEventListener("click", saveCreditLevers);
$("applySuggestion").addEventListener("click", async () => {
  const amount = $("applySuggestion").dataset.amount;
  if (!amount) return;
  const input = $("creditLevers").elements.namedItem("credit_remaining_usd");
  if (input) input.value = amount;
  await saveCreditLevers();
});
$("syncCredits").addEventListener("click", async () => {
  const out = $("creditsSyncResult");
  out.hidden = false; out.textContent = "공급자 동기화 중…";
  try {
    const result = await api("POST", "/api/credits/sync", { notify: true });
    out.textContent = CreditsView.syncSummaryText(result);
    await loadCredits();
  } catch (error) { out.textContent = `동기화 실패: ${error.message}`; }
  refreshState();
});

async function ackCredit(ack) {
  try { await api("POST", "/api/credits/ack", ack); await loadCredits(); } catch (error) { fail(error); }
}

const formValues = (form) => Object.fromEntries(new FormData(form).entries());
$("saveGrant").addEventListener("click", async () => {
  const read = CreditsView.grantFromForm(formValues($("grantForm")));
  if (read.error) { $("grantMessage").textContent = read.error; return; }
  if (!(await confirmDialog(`크레딧 「${read.value.label}」(${read.value.id})을 서버에 저장할까요?`, "저장"))) return;
  try { await api("POST", "/api/credits/grants", { grants: [read.value] }); $("grantMessage").textContent = "저장했습니다"; await loadCredits(); }
  catch (error) { $("grantMessage").textContent = error.message; }
});
$("saveSnapshot").addEventListener("click", async () => {
  const values = formValues($("snapshotForm"));
  const grant = (latestCredits?.cards ?? []).flatMap((c) => c.grants ?? []).find((g) => g.id === values.grantId);
  const read = CreditsView.snapshotFromForm({ ...values, unit: grant?.unit ?? "" }, Date.now());
  if (read.error || !grant) { $("snapshotMessage").textContent = read.error ?? "크레딧을 고르세요"; return; }
  try { await api("POST", "/api/credits/snapshots", { items: [read.value] }); $("snapshotMessage").textContent = "저장했습니다"; await loadCredits(); }
  catch (error) { $("snapshotMessage").textContent = error.message; }
});
const creditsRefresher = UsageView.createRefresher({ load: () => loadCredits(), isVisible: () => !$("credits").hidden && document.visibilityState === "visible" && document.hasFocus() });
document.addEventListener("visibilitychange", () => creditsRefresher.sync());
window.addEventListener("focus", () => creditsRefresher.sync());
window.addEventListener("blur", () => creditsRefresher.sync());
$("reloadCredits").addEventListener("click", () => loadCredits());

// ---- 현황: 아이콘을 정하지 못한 가맹점(MER1121A01) ----
let merchantItems = [];
const seenAt = (iso) => { const d = new Date(iso); return Number.isNaN(d.getTime()) ? "" : d.toLocaleString("ko-KR", { month: "numeric", day: "numeric", hour: "2-digit", minute: "2-digit", hour12: false }); };

async function loadMerchants() {
  const message = $("merchantMessage"), table = $("merchantTable");
  message.hidden = false; message.textContent = "읽는 중…"; table.hidden = true;
  try {
    const result = await api("GET", "/api/dashboard/merchants");
    if (!result.ok) { merchantItems = []; $("merchantTotals").textContent = ""; message.textContent = result.message; return; }
    merchantItems = result.items;
    $("merchantTotals").textContent = `이름 ${result.totals.names}개 · 보낸 사람 ${result.totals.users}명 · 요청 ${result.totals.hits}건`;
    $("merchantRows").replaceChildren(...result.items.map((item) => el("tr", {},
      el("td", { textContent: item.name }), el("td", { class: "num", textContent: String(item.hits) }),
      el("td", { class: "num", textContent: String(item.users) }), el("td", { textContent: seenAt(item.lastAt) }))));
    message.hidden = result.items.length > 0;
    if (!result.items.length) message.textContent = "아직 모인 이름이 없습니다.";
    table.hidden = result.items.length === 0;
  } catch (error) { message.textContent = error.message; }
}
$("reloadMerchants").addEventListener("click", loadMerchants);
$("copyMerchants").addEventListener("click", async () => {
  const text = merchantItems.slice(0, 30).map((item) => `${item.name}\t${item.hits}\t${item.users}`).join("\n");
  try { await navigator.clipboard.writeText(text); $("merchantMessage").hidden = false; $("merchantMessage").textContent = "상위 30개를 복사했습니다(이름·요청 수·보낸 사람)."; }
  catch { $("merchantMessage").hidden = false; $("merchantMessage").textContent = "복사하지 못했습니다."; }
});

// ---- AI 현황 · 학습(AIG1122A01 Step 5) ----
const RULE_STATUS = { candidate: "후보", active: "승인", retired: "폐기" };
// QTA1124A01: 주 단위 한도·월 예산 레버. 옛 하루/월 레버(free_welcome_* 등)는 서버가 더 읽지 않아 화면에서 뺐다(서버 값은 남는다).
const AI_LEVERS = ["pro_weekly", "pro_lifetime", "spend_month_cap_usd", "credit_remaining_usd", "credit_floor_usd", "fallback_minutes"];
const aiCard = (title, value, note = "") => el("div", { class: "card" }, el("div", { class: "muted small", textContent: title }), el("div", { class: "big", textContent: value }), note ? el("div", { class: "muted small", textContent: note }) : null);

async function loadAI() {
  const message = $("aiMessage");
  message.hidden = false; message.textContent = "읽는 중…";
  try {
    const result = await api("GET", "/api/ai/overview");
    if (!result.ok) { message.textContent = result.message; $("aiStats").replaceChildren(); $("aiRuleTable").hidden = true; return; }
    const { stats, config, rules } = result;
    const sum = (filter) => stats.tasks.filter(filter).reduce((n, t) => n + t.count, 0);
    const users = stats.usage.reduce((n, u) => n + u.users, 0);
    $("aiTotals").textContent = `사용자 ${users}명`;
    $("aiStats").replaceChildren(...[
      aiCard("서버 AI 처리(7일)", String(sum((t) => t.status === "done")), `실패 ${sum((t) => t.status === "failed")}건`),
      aiCard("내장 AI / 외부 에이전트", `${sum((t) => t.source === "built_in_ai" && t.status === "done")} / ${sum((t) => t.source === "external_agent" && t.status === "done")}`),
      aiCard("학습 기록(7일)", String((stats.learningEvents.built_in_ai ?? 0) + (stats.learningEvents.external_agent ?? 0)), stats.learningKey ? "서버 봉인 키 있음" : "서버에 AI_LEARNING_KEY 없음(기록 안 남김)"),
      aiCard("오답 노트(7일)", String(stats.feedback)),
      stats.trend ? aiCard("4주 추이(오답 노트 / 학습 기록)", stats.trend.map((w) => `${w.feedback}/${w.events}`).join(" → "),
        `백그라운드 일 내장/외부: ${stats.trend.map((w) => `${w.builtIn}/${w.external}`).join(" → ")}`) : null,
      stats.burn ? aiCard("크레딧 소진", `하루 $${stats.burn.perDayUsd}`,
        `이번 달 $${stats.burn.spentUsd} · 달 끝 예상 $${stats.burn.projectedMonthUsd} / 정지선 $${stats.burn.capUsd}`
        + (stats.burn.creditDaysLeft === null ? " · 잔액 모름" : ` · 잔액(바닥 제외) $${stats.burn.creditLeftUsd} ≈ ${stats.burn.creditDaysLeft}일`)) : null,
      stats.promotion ? aiCard("1단 규칙 승격", stats.promotion.ratio === null ? "-" : `${Math.round(stats.promotion.ratio * 100)}%`, `승인 ${stats.promotion.active} / 전체 ${stats.promotion.total}`) : null,
      aiCard("가맹점 규칙", `${stats.rules.active?.count ?? 0} 승인`, `후보 ${stats.rules.candidate?.count ?? 0} · 1단 적중 ${stats.rules.active?.hits ?? 0}`),
      aiCard("이 맥의 학습 키", result.localLearningKey ? "있음" : "없음", result.localLearningKey ? "" : "API 키 탭에 AI_LEARNING_KEY 저장"),
    ].filter(Boolean));
    $("aiLines").textContent = [result.lines?.spend, result.lines?.routes].filter(Boolean).join("\n");
    $("aiLines").hidden = !$("aiLines").textContent;
    if (config) {
      const form = $("aiLevers");
      for (const name of [...AI_LEVERS, "auto_confidence"]) form[name].value = String(config[name] ?? "");
      form.external_first.checked = config.external_first === true;
    }
    $("aiRuleTotals").textContent = rules.length ? `${rules.length}개` : "";
    $("aiRuleRows").replaceChildren(...rules.map((rule) => el("tr", {},
      el("td", { textContent: rule.pattern }), el("td", { textContent: rule.normalized_title }), el("td", { textContent: rule.category }),
      el("td", { class: "num", textContent: Number(rule.confidence).toFixed(2) }), el("td", { textContent: rule.source }),
      el("td", { textContent: RULE_STATUS[rule.status] ?? rule.status }),
      el("td", {}, ...["active", "retired"].filter((s) => s !== rule.status).map((status) => el("button", {
        textContent: status === "active" ? "승인" : "폐기",
        onclick: async () => { try { await api("POST", "/api/ai/rule", { pattern: rule.pattern, status }); loadAI(); } catch (error) { fail(error); } },
      }))))));
    $("aiRuleTable").hidden = rules.length === 0;
    message.hidden = true;
  } catch (error) { message.textContent = error.message; }
}
$("reloadAI").addEventListener("click", loadAI);
$("aiLevers").addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = event.target, patch = {};
  for (const name of AI_LEVERS) {
    const value = form[name].value.trim();
    if (name === "credit_remaining_usd" && value === "") patch[name] = null; // 모르면 비움
    else patch[name] = Number(value);
  }
  patch.auto_confidence = Number(form.auto_confidence.value);
  patch.external_first = form.external_first.checked;
  if (!(await confirmDialog("서버 AI 운영 레버를 바꿉니다. 모든 사용자에게 바로 적용됩니다.", "저장"))) return;
  try { await api("POST", "/api/ai/config", { patch }); $("aiLeverStatus").textContent = "저장했습니다."; loadAI(); } catch (error) { fail(error); }
});
async function learn(dryRun) {
  const out = $("aiLearnResult");
  out.hidden = false; out.textContent = dryRun ? "시험 실행 중(후보를 올리지 않음)…" : "야간 학습 중…";
  try {
    const result = await api("POST", "/api/ai/learn", { dryRun });
    out.textContent = [
      `학습 기록 ${result.summary.events}건 · 오답 노트 ${result.summary.corrections}건 · 풀지 못함 ${result.unreadable}건`,
      `규칙 후보 ${result.candidates.length}개${result.dryRun ? "(올리지 않음)" : `, 서버에 새로 ${result.uploaded?.added ?? 0}개`}`,
      ...result.candidates.slice(0, 20).map((c) => `  ${c.pattern} → ${c.title} (${c.category}, ${c.confidence})`),
      ...(result.utterances?.groups?.length ? [`처리 못 한 말 꼴 ${result.utterances.groups.length}개(보고만, 서버에 올리지 않음)`,
        ...result.utterances.groups.slice(0, 10).map((g) => `  ${g.shape} ×${g.count} ${Object.entries(g.reasons).map(([k, v]) => `${k} ${v}`).join(" · ")}`)] : []),
      ...(result.utterances?.prompts?.length ? ["프롬프트 후보(사람이 보고 반영)", ...result.utterances.prompts.map((line) => `  ${line}`)] : []),
    ].join("\n");
    if (!result.dryRun) loadAI();
  } catch (error) { out.textContent = error.message; }
}
$("learnDry").addEventListener("click", () => learn(true));
$("learnNow").addEventListener("click", () => learn(false));

// ---- 상태·기록 ----
async function refreshState() {
  try {
    const state = await api("GET", "/api/state");
    $("mode").hidden = !state.dryRun;
    $("busy").textContent = state.busy ? `${state.busy} 중…` : "";
    $("log").textContent = state.logs.join("\n");
    $("log").scrollTop = $("log").scrollHeight;
    const form = $("configForm");
    for (const key of ["host", "bucket", "wranglerConfig"]) if (document.activeElement !== form[key]) form[key].value = state.config[key] ?? "";
    $("configErrors").replaceChildren(...state.configErrors.map((text) => el("li", { textContent: text })));
    return state;
  } catch (error) { $("log").textContent = error.message; }
}

// ---- 공지 ----
let current = { version: 0, items: [] };
let pending = { items: [], remove: [] };
let editing = null;
let previewed = false;

const offset = () => {
  const minutes = -new Date().getTimezoneOffset();
  const sign = minutes >= 0 ? "+" : "-";
  const abs = Math.abs(minutes);
  return `${sign}${String(Math.floor(abs / 60)).padStart(2, "0")}:${String(abs % 60).padStart(2, "0")}`;
};
const toIso = (local) => (local ? `${local}${offset()}` : "");
const toLocal = (iso) => {
  if (!iso) return "";
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return "";
  const pad = (n) => String(n).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
};
const when = (item) => [item.startsAt && `시작 ${new Date(item.startsAt).toLocaleString("ko-KR")}`, item.expiresAt && `끝 ${new Date(item.expiresAt).toLocaleString("ko-KR")}`,
 ].filter(Boolean).join(" · ");

function noticeRow(item, actions) {
  const expired = item.expiresAt && new Date(item.expiresAt) < new Date();
  return el("li", {},
    el("div", {},
      el("div", {}, el("span", { class: `kind ${item.kind}`, textContent: item.kind }), el("strong", { textContent: item.title }), expired ? el("span", { class: "muted", textContent: " (기간 끝남)" }) : null),
      el("div", { class: "body", textContent: item.body }),
      el("div", { class: "meta", textContent: [item.id, when(item), item.titleByLang?.en && `en: ${item.titleByLang.en}`].filter(Boolean).join(" · ") })),
    el("div", { class: "actions" }, actions));
}

async function loadNotices() {
  try {
    current = await api("GET", "/api/announcements");
    $("noticeVersion").textContent = `version ${current.version ?? 0} · ${current.items?.length ?? 0}건`;
    const rows = (current.items ?? []).map((item) => {
      const removing = pending.remove.includes(item.id);
      return noticeRow(item, [
        el("button", { textContent: "고치기", onclick: () => startEdit(item) }),
        el("button", { class: "danger", textContent: removing ? "내리기 취소" : "내리기", onclick: () => toggleRemove(item.id) }),
      ]);
    });
    $("noticeList").replaceChildren(...(rows.length ? rows : [el("li", { class: "muted", textContent: "올라간 공지가 없습니다" })]));
  } catch (error) {
    $("noticeList").replaceChildren(el("li", { class: "bad", textContent: `공지를 읽지 못했습니다: ${error.message}` }));
  }
}

function changed() { previewed = false; $("publishNotices").disabled = true; $("noticePreview").hidden = true; renderPending(); loadNotices(); }

function renderPending() {
  const rows = [
    ...pending.items.map((item) => noticeRow(item, [
      el("button", { textContent: "고치기", onclick: () => startEdit(item) }),
      el("button", { class: "danger", textContent: "빼기", onclick: () => { pending.items = pending.items.filter((x) => x !== item); changed(); } }),
    ])),
    ...pending.remove.map((id) => el("li", {}, el("div", { textContent: `내림: ${id}` }), el("div", { class: "actions" }, el("button", { textContent: "취소", onclick: () => toggleRemove(id) })))),
  ];
  $("pendingList").replaceChildren(...(rows.length ? rows : [el("li", { class: "muted", textContent: "아직 없습니다" })]));
}

function toggleRemove(id) {
  pending.remove = pending.remove.includes(id) ? pending.remove.filter((x) => x !== id) : [...pending.remove, id];
  changed();
}

function startEdit(item) {
  editing = item;
  const form = $("noticeForm");
  form.reset();
  for (const key of ["id", "kind", "title", "body"]) form[key].value = item[key] ?? "";
  form.titleEn.value = item.titleByLang?.en ?? "";
  form.bodyEn.value = item.bodyByLang?.en ?? "";
  form.startsAt.value = toLocal(item.startsAt);
  form.expiresAt.value = toLocal(item.expiresAt);
  form.id.readOnly = true;
  $("formTitle").textContent = `공지 고치기: ${item.id}`;
  $("queueButton").textContent = "고친 내용 넣기";
  $("cancelEdit").hidden = false;
  form.scrollIntoView({ behavior: "smooth" });
}

function endEdit() {
  editing = null;
  const form = $("noticeForm");
  form.reset(); form.id.readOnly = false;
  $("formTitle").textContent = "새 공지";
  $("queueButton").textContent = "변경 목록에 넣기";
  $("cancelEdit").hidden = true;
}

$("cancelEdit").addEventListener("click", endEdit);

async function translateInto(form, { force }) {
  const status = $("translateStatus");
  const needTitle = force || !form.titleEn.value.trim(), needBody = force || !form.bodyEn.value.trim();
  if (!needTitle && !needBody) return true;
  status.textContent = "번역 중…";
  try {
    const result = await api("POST", "/api/translate", { title: needTitle ? form.title.value : "", body: needBody ? form.body.value : "" });
    if (needTitle && result.titleEn) form.titleEn.value = result.titleEn;
    if (needBody && result.bodyEn) form.bodyEn.value = result.bodyEn;
    status.textContent = "번역했어요. 고칠 곳이 있으면 고친 뒤 넣으세요";
    return true;
  } catch (error) { status.textContent = `번역 실패: ${error.message} (영어 칸은 비어 있는 채로 둡니다)`; return false; }
}

$("translateButton").addEventListener("click", () => translateInto($("noticeForm"), { force: true }));

$("noticeForm").addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = event.target;
  await translateInto(form, { force: false });
  const today = new Date(); const stamp = `${String(today.getFullYear()).slice(2)}${String(today.getMonth() + 1).padStart(2, "0")}${String(today.getDate()).padStart(2, "0")}`;
  const item = {
    id: form.id.value.trim() || `notice-${stamp}-${String(Date.now()).slice(-4)}`,
    title: form.title.value, body: form.body.value, kind: form.kind.value,
    startsAt: toIso(form.startsAt.value), expiresAt: toIso(form.expiresAt.value),
    titleByLang: { en: form.titleEn.value }, bodyByLang: { en: form.bodyEn.value },
  };
  pending.items = [...pending.items.filter((x) => x.id !== item.id && x !== editing), item];
  pending.remove = pending.remove.filter((id) => id !== item.id);
  endEdit();
  changed();
});

$("reloadNotices").addEventListener("click", loadNotices);
$("clearPending").addEventListener("click", () => { pending = { items: [], remove: [] }; changed(); });

$("previewNotices").addEventListener("click", async () => {
  try {
    const plan = await api("POST", "/api/announcements/preview", pending);
    $("noticePreview").hidden = false;
    $("noticePreview").textContent = plan.preview + (plan.errors.length ? `\n\n검사 실패:\n- ${plan.errors.join("\n- ")}` : "\n\n검사 통과");
    previewed = plan.errors.length === 0 && (pending.items.length + pending.remove.length) > 0;
    $("publishNotices").disabled = !previewed;
  } catch (error) { fail(error); }
});

$("publishNotices").addEventListener("click", async () => {
  if (!previewed) return;
  const ok = await confirmDialog(`공지 ${pending.items.length}건을 올리고 ${pending.remove.length}건을 내립니다.\n앱 사용자 모두에게 보입니다(최대 35분 안). 계속할까요?`);
  if (!ok) return;
  try {
    $("publishNotices").disabled = true;
    const result = await api("POST", "/api/announcements/publish", { ...pending, baseVersion: current.version ?? 0 });
    $("noticePreview").textContent = `${result.dryRun ? "[연습] " : ""}올렸습니다 → version ${result.next.version}\n${result.preview}`;
    pending = { items: [], remove: [] };
    previewed = false;
    renderPending();
    setTimeout(loadNotices, 1500);
  } catch (error) { fail(error); }
  refreshState();
});

// ---- 시즌 팩 ----
let lastBuild = null;
const kb = (bytes) => `${(bytes / 1024).toFixed(0)}KB`;
const windowText = (windows) => (windows ?? []).map((w) => `${w.from?.month}/${w.from?.day}~${w.to?.month}/${w.to?.day}`).join(", ");

/** 운영 기간 편집기. spans가 null이면 「매니페스트 기간 그대로」. value()는 null 또는 [{from,to}]. */
function scheduleEditor(spans, manifestWindows) {
  const rows = el("div", { class: "spans" });
  const mode = el("select", {},
    el("option", { value: "schedule", textContent: "운영 기간에만 공개" }),
    el("option", { value: "manifest", textContent: `매니페스트 기간 그대로 (${windowText(manifestWindows) || "없음"}, 매년)` }));
  const add = el("button", { type: "button", textContent: "+ 기간 추가", onclick: () => addRow() });
  const spanState = (from, to) => {
    const now = Date.now(), a = Date.parse(from), b = Date.parse(to);
    if (Number.isNaN(a) || Number.isNaN(b)) return "";
    return now < a ? "예정" : now < b ? "공개 중" : "끝남";
  };
  function addRow(span) {
    const from = el("input", { type: "datetime-local", value: span ? toLocal(span.from) : "" });
    const to = el("input", { type: "datetime-local", value: span ? toLocal(span.to) : "" });
    const badge = el("span", { class: "meta" });
    const update = () => { badge.textContent = from.value && to.value ? spanState(toIso(from.value), toIso(to.value)) : ""; };
    from.addEventListener("input", update); to.addEventListener("input", update); update();
    const row = el("div", { class: "span-row" }, from, el("span", { textContent: "~" }), to, badge,
      el("button", { type: "button", class: "danger", textContent: "빼기", onclick: () => row.remove() }));
    row.read = () => ({ from: from.value ? `${from.value}:00${offset()}` : "", to: to.value ? `${to.value}:00${offset()}` : "" });
    rows.append(row);
  }
  const sync = () => { rows.hidden = add.hidden = mode.value !== "schedule"; };
  mode.value = spans === null || spans === undefined ? "manifest" : "schedule";
  for (const span of spans ?? []) addRow(span);
  if (mode.value === "schedule" && !(spans ?? []).length) addRow();
  mode.addEventListener("change", () => { if (mode.value === "schedule" && !rows.children.length) addRow(); sync(); });
  sync();
  return {
    node: el("div", { class: "editor" }, mode, rows, add),
    value: () => mode.value === "manifest" ? null : [...rows.children].map((row) => row.read()).filter((s) => s.from || s.to),
  };
}

const describe = (schedule) => schedule === null ? "매니페스트 기간 그대로" : schedule.length
  ? schedule.map((s) => `${new Date(s.from).toLocaleString("ko-KR")} ~ ${new Date(s.to).toLocaleString("ko-KR")}`).join("\n") : "꺼 둠(기간 없음)";

const fileUrl = (pack, path) => `/api/pack-file?dir=${encodeURIComponent(pack.dir)}&path=${encodeURIComponent(path)}&t=${encodeURIComponent(TOKEN)}`;

/** 카드뉴스식 접이식 카드: 접으면 아이콘·이름·상태, 펼치면 내용. */
function card({ pack, title, meta, badge, body }) {
  const cover = pack?.cover ? el("img", { class: "cover", src: fileUrl(pack, pack.cover), alt: "" }) : el("div", { class: "cover empty", textContent: "📦" });
  return el("details", { class: "card" },
    el("summary", {}, cover, el("div", {}, el("strong", { textContent: title }), badge ? el("span", { class: "chip", textContent: badge }) : null, el("div", { class: "meta", textContent: meta }))),
    el("div", { class: "card-body" }, body));
}

/** 팩 내용 보기: 이미지 모아 보기, 음원 재생, 안내 글, 슬롯. */
function packContents(pack) {
  const images = pack.files.filter((f) => f.kind === "image");
  const parts = [];
  if (pack.intro.length) parts.push(el("div", {}, el("h3", { textContent: "앱에 보이는 안내 글" }), ...pack.intro.map((i) => el("p", { class: "intro", textContent: `${i.title ? `[${i.title}] ` : ""}${i.text}` }))));
  if (images.length) parts.push(el("div", {}, el("h3", { textContent: `이미지 ${images.length}개` }),
    el("div", { class: "thumbs" }, images.map((f) => el("div", { class: "thumb" }, el("img", { src: fileUrl(pack, f.path), alt: f.id, loading: "lazy" }), `${f.id} · ${kb(f.bytes)}`)))));
  if (pack.audio.length) parts.push(el("div", {}, el("h3", { textContent: "음원" }), ...pack.audio.map((a) => el("div", {},
    el("div", { class: "meta", textContent: `${a.title} · ${a.seconds}초${pack.lyricLines ? ` · 가사 ${pack.lyricLines}줄` : ""}` }),
    a.asset ? el("audio", { controls: true, preload: "none", src: fileUrl(pack, a.asset) }) : null))));
  const chips = [...pack.slots.map((s) => `슬롯 ${s}`), ...pack.actors.map((a) => `등장 ${a}`), ...pack.menuIcons.map((m) => `메뉴 ${m}`)];
  if (chips.length) parts.push(el("div", {}, el("h3", { textContent: "구성" }), el("div", { class: "chips" }, chips.map((t) => el("span", { textContent: t })))));
  if (pack.credits.length) parts.push(el("div", { class: "meta", textContent: pack.credits.join("\n") }));
  return parts;
}

async function loadPacks() {
  try {
    const data = await api("GET", "/api/packs");
    const live = data.catalog?.packs ?? [];
    $("catalogList").className = "cards";
    $("localList").className = "cards";
    $("catalogList").replaceChildren(...(data.catalogError ? [el("li", { class: "bad", textContent: data.catalogError })]
      : live.length ? live.map((entry) => {
        const editor = scheduleEditor(entry.schedule ?? null, entry.windows);
        const mine = data.local.find((p) => p.id === entry.id && !p.error);
        const spanText = entry.schedule === undefined ? "매니페스트 기간(매년)" : entry.schedule.length ? `기간 ${entry.schedule.length}칸` : "꺼 둠";
        return card({ pack: mine, title: `${entry.id} · v${entry.version}`, badge: "서버", meta: [spanText, entry.archive && kb(entry.archive.bytes), entry.updatedAt && `올린 때 ${new Date(entry.updatedAt).toLocaleString("ko-KR")}`].filter(Boolean).join(" · "),
          body: [
            ...(mine ? packContents(mine) : [el("div", { class: "meta", textContent: "이 맥에 같은 팩 폴더가 없어 내용을 미리 볼 수 없습니다." })]),
            editor.node,
            el("div", { class: "row" },
              el("button", { class: "primary", textContent: "기간 배포", onclick: () => deploySchedule(entry, editor.value()) }),
              el("button", { class: "danger", textContent: "카탈로그에서 내리기", onclick: () => withdraw(entry.id) }))] });
      })
      : [el("li", { class: "muted", textContent: "서버에 올라간 팩이 없습니다(앱은 번들 시드를 씁니다)" })]));
    $("localList").replaceChildren(...data.local.map((pack) => {
      if (pack.error) return el("li", { class: "bad", textContent: `${pack.dir}: ${pack.error}` });
      const onServer = live.find((entry) => entry.id === pack.id);
      const blocked = Boolean(onServer && onServer.version >= pack.version);
      const state = !onServer ? "서버에 없음" : blocked ? `서버에 v${onServer.version} 있음 — 기간만 바꾸려면 위에서, 새로 올리려면 manifest.json의 version을 올리세요` : `서버 v${onServer.version} → v${pack.version} (기기는 옛 버전을 지우고 새로 받음)`;
      const editor = blocked ? null : scheduleEditor(onServer ? onServer.schedule ?? null : null, pack.windows);
      return card({ pack, title: `${pack.title} (${pack.id}) · v${pack.version}`, badge: onServer ? (blocked ? "서버와 같음" : "새 버전") : "미배포",
        meta: [`파일 ${pack.assets}개 ${kb(pack.bytes)}`, state].join(" · "),
        body: [...packContents(pack), el("div", { class: "meta", textContent: pack.dir }), editor?.node ?? null,
          blocked ? null : el("div", { class: "row" },
            el("button", { class: "primary", textContent: "배포", onclick: () => deployNow(pack, editor.value()) }),
            el("button", { textContent: "묶어서 미리보기", onclick: () => build(pack, editor.value()) }))] });
    }));
  } catch (error) { $("catalogList").replaceChildren(el("li", { class: "bad", textContent: error.message })); }
}

async function deploySchedule(entry, schedule) {
  const ok = await confirmDialog(`${entry.id} v${entry.version}의 공개 기간을 배포합니다.\n\n${describe(schedule)}\n\n같은 버전을 이미 받은 기기는 다시 받지 않고 그대로 씁니다. 앱은 최대 35분 안에 따릅니다. 계속할까요?`);
  if (!ok) return;
  try {
    const result = await api("POST", "/api/packs/schedule", { id: entry.id, schedule });
    $("packOut").hidden = false;
    $("packOut").textContent = `${result.dryRun ? "[연습] " : ""}기간을 배포했습니다: ${entry.id}\n${describe(schedule)}`;
    setTimeout(loadPacks, 1500);
  } catch (error) { fail(error); }
  refreshState();
}

/** 묶기 → 확인 → 올리기를 한 번에. */
async function deployNow(pack, schedule) {
  const ok = await confirmDialog(`${pack.id} v${pack.version}을(를) 묶어서 바로 배포합니다.\n공개 기간: ${describe(schedule)}\n파일을 먼저, 카탈로그를 나중에 올립니다. 앱 사용자 모두에게 보입니다. 계속할까요?`);
  if (!ok) return;
  try {
    $("packOut").hidden = false;
    $("packOut").textContent = "묶는 중…";
    const built = await api("POST", "/api/packs/build", { dir: pack.dir, schedule });
    $("packOut").textContent = `묶었습니다(${built.entry.archive.bytes.toLocaleString()}바이트). 올리는 중…`;
    const result = await api("POST", "/api/packs/publish", { buildId: built.buildId });
    $("packOut").textContent = `${result.dryRun ? "[연습] " : ""}배포했습니다: ${result.entry.id} v${result.entry.version}\n이어받기(Range) 확인: ${result.check.skipped ? "생략" : result.check.ok ? "206 통과" : `실패 (${result.check.status})`}`;
    $("publishPack").hidden = true; lastBuild = null;
    setTimeout(loadPacks, 1500);
  } catch (error) { $("packOut").textContent = `배포 실패: ${error.message}`; }
  refreshState();
}

async function build(pack, schedule) {
  try {
    $("packOut").hidden = false;
    $("packOut").textContent = "묶는 중…";
    const result = await api("POST", "/api/packs/build", { dir: pack.dir, schedule });
    lastBuild = result;
    $("packOut").textContent = `묶었습니다: ${result.entry.archive.key} (${result.entry.archive.bytes.toLocaleString()}바이트)\nsha256 ${result.entry.archive.sha256}\n공개 기간: ${describe(result.entry.schedule ?? null)}\n\n올릴 카탈로그:\n${JSON.stringify(result.catalogAfter, null, 2)}`;
    $("publishPack").hidden = false;
  } catch (error) { $("packOut").textContent = error.message; $("publishPack").hidden = true; }
  refreshState();
}

$("publishPack").addEventListener("click", async () => {
  if (!lastBuild) return;
  const ok = await confirmDialog(`${lastBuild.entry.id} v${lastBuild.entry.version}을(를) 올립니다.\n파일을 먼저, 카탈로그를 나중에 올립니다. 앱이 다음에 켜질 때 받습니다. 계속할까요?`);
  if (!ok) return;
  try {
    $("publishPack").hidden = true;
    const result = await api("POST", "/api/packs/publish", { buildId: lastBuild.buildId });
    $("packOut").textContent = `${result.dryRun ? "[연습] " : ""}올렸습니다: ${result.entry.id} v${result.entry.version}\n이어받기(Range) 확인: ${result.check.skipped ? "생략" : result.check.ok ? "206 통과" : `실패 (${result.check.status})`}`;
    lastBuild = null;
    setTimeout(loadPacks, 1500);
  } catch (error) { fail(error); }
  refreshState();
});

async function withdraw(id) {
  const ok = await confirmDialog(`서버 카탈로그에서 ${id}을(를) 뺍니다.\n새로 받는 기기는 없고, 이미 받은 기기와 번들 시드는 그대로입니다. 계속할까요?`);
  if (!ok) return;
  try { await api("POST", "/api/packs/withdraw", { id }); setTimeout(loadPacks, 1500); } catch (error) { fail(error); }
  refreshState();
}

$("reloadPacks").addEventListener("click", loadPacks);

// ---- 초기화(ADM1120A03) ----
let resetPlan = null; // 미리보기 때 읽은 baseVersion·baseCatalogHash와 범위
const scopes = () => ({ notices: $("scopeNotices").checked, packs: $("scopePacks").checked, schedules: $("scopeSchedules").checked });
const describeSchedule = (spans) => (spans === null ? "매니페스트 기간" : spans.length ? spans.map((s) => `${s.from} ~ ${s.to}`).join(", ") : "꺼 둠");

function syncResetButtons() {
  $("applyReset").disabled = !(resetPlan && $("resetConfirm").value === "초기화" && resetPlan.errors.length === 0);
}

async function loadReset() {
  try {
    const state = await api("GET", "/api/reset/state");
    $("resetState").replaceChildren(
      el("div", { class: "card" }, el("b", { textContent: "공지" }), el("div", { textContent: `version ${state.announcements.version} · ${state.announcements.count}건` }),
        ...state.announcements.items.map((item) => el("div", { class: "muted", textContent: `${item.id} · ${item.title}` }))),
      el("div", { class: "card" }, el("b", { textContent: "팩 카탈로그" }),
        ...(state.catalog.packs.length ? state.catalog.packs.map((p) => el("div", { textContent: `${p.id} v${p.version} · ${describeSchedule(p.schedule)}` })) : [el("div", { class: "muted", textContent: "비어 있음" })])));
    $("resetLast").textContent = state.lastReset ? `되돌릴 수 있는 마지막 초기화: ${state.lastReset.dir}` : "되돌릴 초기화 기록이 없습니다";
    $("restoreReset").disabled = !state.lastReset;
  } catch (error) { $("resetState").replaceChildren(el("div", { class: "muted", textContent: error.message })); }
}

$("reloadReset").addEventListener("click", () => { resetPlan = null; syncResetButtons(); loadReset(); });
$("resetConfirm").addEventListener("input", syncResetButtons);
for (const id of ["scopeNotices", "scopePacks", "scopeSchedules"]) $(id).addEventListener("change", () => { resetPlan = null; for (const out of ["resetBefore", "resetAfter"]) $(out).hidden = true; syncResetButtons(); });

$("previewReset").addEventListener("click", async () => {
  try {
    const result = await api("POST", "/api/reset/preview", { scopes: scopes() });
    resetPlan = { ...result, scopes: scopes() };
    $("resetBefore").textContent = JSON.stringify(result.before, null, 2);
    $("resetAfter").textContent = JSON.stringify(result.after, null, 2) + (result.errors.length ? `\n\n검사 실패:\n${result.errors.join("\n")}` : "");
    $("resetBefore").hidden = $("resetAfter").hidden = false;
    syncResetButtons();
  } catch (error) { fail(error); }
});

$("applyReset").addEventListener("click", async () => {
  const chosen = resetPlan.scopes;
  const lines = [chosen.notices && "서버의 공지를 모두 내립니다", chosen.packs && "서버의 시즌 팩 카탈로그를 비웁니다(R2의 팩 파일은 그대로)", !chosen.packs && chosen.schedules && "팩 운영 기간을 지웁니다(매니페스트 기간으로 돌아감)"].filter(Boolean);
  const ok = await confirmDialog(`${lines.join("\n")}.\n앱 사용자 모두에게 보입니다(최대 35분 안). 직전 상태는 백업되고 「방금 초기화 되돌리기」로 되돌릴 수 있습니다. 계속할까요?`);
  if (!ok) return;
  try {
    const result = await api("POST", "/api/reset/apply", { scopes: chosen, baseVersion: resetPlan.baseVersion, baseCatalogHash: resetPlan.baseCatalogHash, confirm: $("resetConfirm").value });
    $("resetConfirm").value = ""; resetPlan = null; syncResetButtons();
    $("resetLast").textContent = `${result.dryRun ? "[연습] " : ""}초기화했습니다: ${result.dir}`;
    setTimeout(loadReset, 1500);
  } catch (error) { fail(error); }
  refreshState();
});

$("restoreReset").addEventListener("click", async () => {
  const ok = await confirmDialog("방금 초기화하기 직전의 공지와 팩 카탈로그를 그대로 다시 올립니다. 그 뒤에 바뀐 서버 내용은 덮어씁니다. 계속할까요?");
  if (!ok) return;
  try { await api("POST", "/api/reset/restore", {}); setTimeout(loadReset, 1500); } catch (error) { fail(error); }
  refreshState();
});

// ---- API 키(KEY1121A01) ----
// 서버는 원문을 주지 않는다(masked만). 입력 칸은 보낸 뒤 바로 비운다.
const EXPIRY_LABEL = { expired: "만료됨", soon7: "7일 이내", soon30: "30일 이내", ok: "여유", none: "만료일 없음" };
const expiryText = (key) => {
  const { state, days } = key.expiry;
  if (state === "none") return "만료일 없음";
  if (state === "expired") return `만료됨 · ${key.expiresAt}`;
  return `${key.expiresAt} · ${days === 0 ? "오늘까지" : `${days}일 남음`}`;
};

function copyButton(text) {
  return el("button", { class: "mini", textContent: "복사", onclick: async (event) => {
    try { await navigator.clipboard.writeText(text); event.target.textContent = "복사됨"; setTimeout(() => (event.target.textContent = "복사"), 1500); }
    catch { alert("복사하지 못했습니다. 명령을 직접 골라 복사하세요."); }
  } });
}

function keyCard(key) {
  const where = key.where === "server" ? "서버 시크릿" : key.where === "mac" ? "이 맥 전용" : "앱 빌드";
  const presence = key.where === "server"
    ? (key.onServer === null ? "서버: 미확인(위 「서버 시크릿 이름 읽기」)" : key.onServer ? "서버: 들어 있음" : "서버: 없음")
    : key.where === "mac"
      ? "이 맥 크레딧 동기화에만 사용(서버·앱 미전송)"
      : ({ empty: "앱 빌드 설정: 비어 있음", same: "앱 빌드 설정: 저장한 값과 같음", different: "앱 빌드 설정: 저장한 값과 다름", filled: "앱 빌드 설정: 채워져 있음(이 맥에는 미저장)" })[key.inAppBuild];
  const presenceBad = key.where === "server" ? key.onServer === false : key.where === "mac" ? false : (key.inAppBuild === "empty" || key.inAppBuild === "different");

  const input = key.multiline
    ? el("textarea", { class: "secret-area", rows: 3, placeholder: ".p8 파일 내용 전체", autocomplete: "off", spellcheck: false })
    : el("input", { type: "password", placeholder: key.hasValue ? "새 값으로 교체" : "키 값 붙여 넣기", autocomplete: "off", spellcheck: false });
  const save = el("button", { class: "primary", textContent: key.hasValue ? "교체" : "저장", onclick: async () => {
    const value = input.value;
    input.value = "";
    if (!value.trim()) return alert("값을 넣으세요");
    if (key.danger && !(await confirmDialog(`${key.name}: ${key.danger}\n이 맥에만 저장하고 서버에는 넣지 않습니다. 계속할까요?`, "저장"))) return;
    try { renderKeys(await api("POST", "/api/keys/set", { name: key.name, value })); } catch (error) { fail(error); }
    refreshState();
  } });
  const remove = el("button", { class: "danger", textContent: "삭제", disabled: !key.hasValue, onclick: async () => {
    const ok = await confirmDialog(`${key.name}: 이 맥에 저장한 값을 지웁니다.\nCloudflare 시크릿·앱 빌드 설정은 그대로입니다(서버에서 빼려면 wrangler secret delete를 따로). 계속할까요?`, "지우기");
    if (!ok) return;
    try { renderKeys(await api("POST", "/api/keys/delete", { name: key.name })); } catch (error) { fail(error); }
    refreshState();
  } });

  const date = el("input", { type: "date", value: key.expiresAt ?? "" });
  const note = el("input", { placeholder: "갱신 주기·메모(예: 2년마다 연장 신청)", maxLength: 200, value: key.note ?? "" });
  const saveMeta = el("button", { textContent: "만료일 저장", onclick: async () => {
    try { renderKeys(await api("POST", "/api/keys/meta", { name: key.name, expiresAt: date.value || null, note: note.value })); } catch (error) { fail(error); }
    refreshState();
  } });

  // 「오늘 쓴 수」는 「API 사용량」 탭과 같은 응답에서 읽는다(API1124A01). 값이 없으면 지금 문구를 유지한다.
  const usedToday = UsageView.keyUsageText(key.usageRef, latestUsage);
  const usage = key.usage.kind === "limit"
    ? [el("div", {}, el("span", { class: "usage limit", textContent: "한도" }), ` ${key.usage.limit}`),
      usedToday ? el("div", {}, `오늘 쓴 수: ${usedToday}`) : el("div", { class: "muted" }, "오늘 쓴 수: 확인 불가 — ", key.usage.reason)]
    : [el("div", {}, el("span", { class: `usage ${key.usage.kind}`, textContent: key.usage.label }), el("span", { class: "muted", textContent: ` ${key.usage.reason}` })),
      usedToday ? el("div", {}, `오늘 쓴 수: ${usedToday}`) : null];

  const dropSlot = key.custom ? el("button", { class: "danger mini", textContent: "칸 지우기", onclick: async () => {
    if (!(await confirmDialog(`${key.name}: 직접 추가한 칸과 이 맥에 저장한 값·만료일을 지웁니다. 계속할까요?`, "지우기"))) return;
    try { renderKeys(await api("POST", "/api/keys/custom-remove", { name: key.name })); } catch (error) { fail(error); }
    refreshState();
  } }) : null;

  return el("div", { class: `keycard exp-${key.expiry.state}` },
    el("div", { class: "row between top" },
      el("div", {},
        el("code", { class: "keyname", textContent: key.name }),
        el("span", { class: `chip where ${key.where}`, textContent: where }),
        key.optional ? el("span", { class: "chip where", textContent: "선택" }) : null,
        dropSlot,
        el("div", { class: "muted small", textContent: `${key.group} · ${key.provider}` })),
      el("div", { class: "right" },
        el("div", { class: key.hasValue ? "good" : "muted", textContent: key.hasValue ? `저장됨 ${key.masked}` : "이 맥에 없음" }),
        key.savedAt ? el("div", { class: "muted small", textContent: new Date(key.savedAt).toLocaleString("ko-KR") }) : null,
        el("div", { class: presenceBad ? "bad small" : "muted small", textContent: presence }))),
    el("div", { class: "desc" }, el("div", { textContent: key.feature }), el("div", { class: "muted small", textContent: `없으면: ${key.missing}` }),
      key.danger ? el("div", { class: "bad small", textContent: `주의: ${key.danger}` }) : null),
    el("div", { class: "sub" }, el("h4", { textContent: "사용량" }), ...usage, el("div", { class: "muted small", textContent: `확인하는 곳: ${key.usage.where}` })),
    el("div", { class: "sub" }, el("h4", {}, "만료일 ", el("span", { class: `exp ${key.expiry.state}`, textContent: expiryText(key) })),
      el("div", { class: "muted small", textContent: `자동으로 알려 주는 공급자 없음 · ${key.expiryHint}` }),
      el("div", { class: "row" }, date, note, saveMeta)),
    el("div", { class: "sub" }, el("h4", { textContent: "입력 · 교체 · 삭제" }), el("div", { class: "row" }, input, save, remove)),
    el("details", { class: "apply" }, el("summary", { textContent: `반영 방법 — ${key.apply.how}` }),
      ...key.apply.commands.map((command) => el("div", { class: "cmd" }, el("code", { textContent: command }), copyButton(command))),
      key.where === "server" ? el("div", { class: "muted small", textContent: "첫 줄은 이 맥에 저장한 값을 화면에 찍지 않고 바로 넘깁니다. 둘째 줄은 값을 직접 붙여 넣습니다. 시크릿을 넣으면 Worker가 새 버전으로 바뀝니다." }) : null));
}

function renderKeys(view) {
  $("keyFile").textContent = `${view.file}${view.fileMode ? ` (${view.fileMode})` : " (아직 없음)"}`;
  $("legacyBox").hidden = !view.legacyFile;
  $("legacyText").textContent = view.legacyFile ? `처음 판의 키 파일 ${view.legacyFile}이(가) 남아 있습니다. 옮겨 온 뒤(이미 있는 이름은 덮지 않음) 확인하고 옛 파일은 직접 지우세요.` : "";
  // 설정 탭: wrangler 경로를 붙인 secret put 명령(값 없음).
  $("secretCommands").replaceChildren(...view.keys.filter((key) => key.where === "server").map((key) =>
    el("div", { class: "cmd" }, el("code", { textContent: key.apply.commands[0] }), copyButton(key.apply.commands[0]))));
  const counts = view.keys.reduce((acc, key) => { acc[key.expiry.state] = (acc[key.expiry.state] ?? 0) + 1; return acc; }, {});
  const stored = view.keys.filter((key) => key.hasValue).length;
  $("keySummary").textContent = [`${stored}/${view.keys.length}개 저장`, counts.expired && `만료 ${counts.expired}`, counts.soon7 && `7일 이내 ${counts.soon7}`, counts.soon30 && `30일 이내 ${counts.soon30}`,
    view.serverCheckedAt && `서버 확인 ${new Date(view.serverCheckedAt).toLocaleTimeString("ko-KR")}`].filter(Boolean).join(" · ");
  // 종류(서버 외부 / 서버 내부 / 앱 / 연동 예정)별로 나누고, 그 안은 기능 묶음별로.
  $("keyList").replaceChildren(...Object.entries(view.kinds).flatMap(([kind, label]) => {
    const keys = view.keys.filter((key) => key.kind === kind);
    if (!keys.length) return [];
    const groups = [...new Set(keys.map((key) => key.group))];
    return [el("h2", { class: "kind-title", textContent: `${label} (${keys.filter((key) => key.hasValue).length}/${keys.length})` }),
      ...groups.flatMap((group) => [groups.length > 1 ? el("h3", { textContent: group }) : null, ...keys.filter((key) => key.group === group).map(keyCard)])];
  }));
}

async function loadKeys() {
  // 오늘 쓴 수(서버 응답, 60초 캐시)를 먼저 읽는다. 실패해도 키 목록은 그대로 보인다.
  try { latestUsage = await api("GET", "/api/api-usage"); } catch { latestUsage = null; }
  try { renderKeys(await api("GET", "/api/keys")); }
  catch (error) { $("keyList").replaceChildren(el("p", { class: "bad", textContent: `키 목록을 읽지 못했습니다: ${error.message}` })); }
}
$("reloadKeys").addEventListener("click", loadKeys);
$("migrateKeys").addEventListener("click", async () => {
  try { const result = await api("POST", "/api/keys/migrate", {}); renderKeys(result); alert(`${result.migrated}칸을 옮겼습니다. 확인 뒤 옛 파일을 직접 지우세요.`); } catch (error) { fail(error); }
  refreshState();
});
$("customForm").addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = event.target;
  try {
    renderKeys(await api("POST", "/api/keys/custom", { name: form.elements.namedItem("name").value.trim(), provider: form.provider.value, feature: form.feature.value, where: form.where.value }));
    form.reset();
  } catch (error) { fail(error); }
  refreshState();
});
$("readServerSecrets").addEventListener("click", async () => {
  try { renderKeys(await api("POST", "/api/keys/server-list", {})); } catch (error) { fail(error); }
  refreshState();
});

// ---- 설정 ----
$("configForm").addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = event.target;
  try {
    await api("POST", "/api/config", { host: form.host.value, bucket: form.bucket.value, wranglerConfig: form.wranglerConfig.value });
    await refreshState(); loadNotices(); loadKeys();
  } catch (error) { $("configErrors").replaceChildren(...error.message.split("\n").map((text) => el("li", { textContent: text }))); }
});

refreshState().then(() => { loadNotices(); loadKeys(); });
setInterval(refreshState, 3000);

let cityPreview;
$("buildCities").addEventListener("click", async () => {
  $("buildCities").disabled = true;
  $("publishCities").hidden = true;
  $("cityList").replaceChildren();
  $("cityResult").textContent = "장소와 파일을 검사하고 있습니다…";
  try {
    cityPreview = await api("POST", "/api/trip-packs/build", {});
    for (const pack of cityPreview.packs) {
      $("cityList").append(el("div", { class: "card" },
        el("strong", { textContent: pack.nameKo + " · v" + pack.version }),
        el("p", { textContent: pack.city + " · 장소 " + pack.count.toLocaleString() + "곳 · " + Math.ceil(pack.archive.bytes / 1024) + " KiB" })));
    }
    $("cityResult").textContent = "검사 완료 · " + cityPreview.packs.length + "개 도시";
    $("publishCities").textContent = cityPreview.dryRun ? "게시 연습" : "도시 팩 게시";
    $("publishCities").hidden = false;
  } catch (error) { $("cityResult").textContent = error.message; }
  finally { $("buildCities").disabled = false; }
});

$("publishCities").addEventListener("click", async () => {
  const { buildId, packs, dryRun } = cityPreview;
  const summary = packs.map(p => p.nameKo + " v" + p.version).join(", ");
  if (!await confirmDialog(summary + "\n" + (dryRun ? "실제 전송 없이 게시를 연습합니다." :
    "새 버전의 장소와 도시별 색인 파일을 먼저 올린 뒤 공개 목록을 갱신합니다."), dryRun ? "연습" : "게시")) return;
  $("buildCities").disabled = true;
  $("publishCities").hidden = true;
  $("cityResult").textContent = "게시 순서를 확인하고 있습니다…";
  try {
    const result = await api("POST", "/api/trip-packs/publish", { buildId, confirm: true });
    $("cityResult").textContent = result.dryRun ? "연습 완료 · 실제 전송 없음" :
      result.count ? result.count + "개 도시 게시 완료 · 검색 색인을 별도로 갱신하세요." : "변경된 도시가 없습니다.";
  } catch (error) { $("cityResult").textContent = error.message; }
  finally { $("buildCities").disabled = false; }
});
