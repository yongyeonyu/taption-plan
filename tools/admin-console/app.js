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
const tabs = [...document.querySelectorAll("button[data-tab]")];
// 이미 실행 중인 구버전 서버에서는 새 정적 파일을 제공하지 않는다.
const reportView = typeof createReportView === "function"
  ? createReportView(() => showTab(tabs.find(t => t.dataset.tab === "keys")))
  : { load() {
      $("reportControls").hidden = true;
      $("reportStatus").textContent = "제보·로그를 보려면 운영 콘솔을 최신 버전으로 다시 실행해 주세요.";
    }, clear() {} };
let packTab = $("packTabs").querySelector("button");
$("packTab").addEventListener("click", () => showTab(packTab));
const more = $("moreTabs");
let activeTab;
function showTab(tab) {
  const extra = more.contains(tab);
  more.open = false;
  if (extra) more.querySelector("summary").focus();
  if (tab === activeTab) return;
  if (activeTab?.dataset.tab === "reports") reportView.clear();
  activeTab = tab;
  const packs = $("packTabs").contains(tab);
  if (packs) packTab = tab;
  $("packTabs").hidden = !packs;
  $("packTab").classList.toggle("on", packs);
  $("packTab").setAttribute("aria-pressed", String(packs));
  more.classList.toggle("on", extra);
  for (const other of tabs) {
    other.classList.toggle("on", other === tab);
    other.setAttribute("aria-pressed", String(other === tab));
    $(other.dataset.tab).hidden = other !== tab;
  }
  const id = tab.dataset.tab;
  history.replaceState(null, "", "#" + id);
  const load = { reports: reportView.load, packs: loadPacks, tripPacks: loadCities, notices: loadNotices, reset: loadReset,
    status: loadMerchants, ai: loadAI, keys: loadKeys, settings: loadKeys };
  load[id]?.();
  usageRefresher.sync();
  creditsRefresher.sync();
}
for (const tab of tabs) tab.addEventListener("click", () => showTab(tab));
document.addEventListener("click", event => {
  if (!more.contains(event.target)) more.open = false;
});
document.addEventListener("keydown", event => {
  if (more.open && event.key === "Escape") {
    more.open = false;
    more.querySelector("summary").focus();
  }
});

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
    if (packProgress && state.packProgress?.id === packProgress.id) advancePackStep(state.packProgress.stage);
    $("mode").textContent = state.dryRun ? "연습 모드" : "운영 모드";
    $("mode").className = state.dryRun ? "practice" : "live";
    $("busy").textContent = state.busy ? `${state.busy} 중…` : "";
    $("log").textContent = state.logs.join("\n");
    $("log").scrollTop = $("log").scrollHeight;
    const form = $("configForm");
    for (const key of ["host", "bucket", "wranglerConfig"]) if (!form.dataset.edited && document.activeElement !== form[key]) form[key].value = state.config[key] ?? "";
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
// 앱의 기본 기간은 끝날까지 포함한다. 직접 지정한 기간만 종료일 00시에 끝난다.
const windowText = windows => (windows ?? []).map(({ year, from, to, rule, fromTime, toTime }) => {
  if (rule?.kind === "nthWeekday") {
    const nth = rule.nth === -1 ? "마지막" : rule.nth + "번째";
    return `${year ? year + "년" : "매년"} ${rule.month}월 ${nth} ${"일월화수목금토"[rule.weekday - 1]}요일`;
  }
  if (!from || !to) return "팩의 기본 규칙";
  const pad = n => String(n).padStart(2, "0");
  const next = to.month * 100 + to.day < from.month * 100 + from.day;
  const start = `${year ? year + "-" : "매년 "}${pad(from.month)}-${pad(from.day)}`;
  const end = `${year ? (next ? year + 1 : year) + "-" : ""}${pad(to.month)}-${pad(to.day)}`;
  const custom = (fromTime && fromTime !== "00:00") || (toTime && toTime !== "23:59");
  return `${start} ~ ${end}${custom ? " (팩 지정 시각)" : "까지"}`;
}).join(", ");

const midnight = (day) => day + "T00:00:00+09:00";
const koreaDay = (iso) => new Date(Date.parse(iso) + 9 * 3_600_000).toISOString().slice(0, 10);
const describe = (schedule) => schedule == null ? "매니페스트 기간 그대로" : schedule.length
  ? schedule.map((s) => `${koreaDay(s.from)} 시작 ~ ${koreaDay(s.to)} 종료`).join(", ") : "공개 중지";
const legacyTime = (span) => [span.from, span.to].some((value) => Date.parse(value) !== Date.parse(midnight(koreaDay(value))));
const expired = (spans) => spans?.length > 0 && spans.every(s => Date.parse(s.to) <= Date.now());

// 화면에서도 저장할 때도 한국 시간 기준으로 시작일은 포함하고 종료일은 제외한다.
function scheduleEditor(spans, manifestWindows) {
  const rows = el("div", { class: "spans" });
  const mode = el("select", { ariaLabel: "공개 방식" },
    el("option", { value: "schedule", textContent: "날짜 지정" }),
    el("option", { value: "manifest", textContent: `기본 기간 (${windowText(manifestWindows) || "없음"})` }),
    el("option", { value: "off", textContent: "공개 중지" }));
  const add = el("button", { type: "button", textContent: "+ 기간 추가", onclick: () => { addRow(); settingsChanged(); } });
  const legacy = spans?.some(legacyTime);
  function addRow(span) {
    const from = el("input", { type: "date", required: true, value: span ? koreaDay(span.from) : "" });
    const to = el("input", { type: "date", required: true, value: span ? koreaDay(span.to) : "" });
    const badge = el("span", { class: "meta" });
    const update = () => {
      const now = Date.now(), start = Date.parse(midnight(from.value)), end = Date.parse(midnight(to.value));
      to.setCustomValidity(end <= start ? "종료일은 시작일 다음 날부터 선택해 주세요." : "");
      badge.textContent = !from.value || !to.value ? "" : end <= start ? "날짜 확인" : now < start ? "예정" : now < end ? "공개 기간" : "종료";
    };
    from.addEventListener("input", update);
    to.addEventListener("input", update);
    update();
    const row = el("div", { class: "span-row" }, el("label", {}, "시작일", from), el("label", {}, "종료일 (미포함)", to), badge,
      el("button", { type: "button", textContent: "빼기", onclick: () => {
        row.remove();
        settingsChanged();
        if (!rows.children.length) addRow();
      } }));
    row.read = () => {
      update();
      if (!from.checkValidity() || !to.checkValidity()) throw new Error("시작일과 종료일을 모두 지정하고, 종료일은 시작일 다음 날부터 선택해 주세요.");
      return { from: midnight(from.value), to: midnight(to.value) };
    };
    rows.append(row);
  }
  function sync() {
    rows.hidden = add.hidden = mode.value !== "schedule";
    if (!rows.hidden && !rows.children.length) addRow();
  }
  mode.value = spans == null ? "manifest" : spans.length ? "schedule" : "off";
  for (const span of spans ?? []) addRow(span);
  mode.addEventListener("change", sync);
  sync();
  return {
    node: el("div", { class: "editor" }, mode, rows, add,
      legacy && el("div", { class: "practice", textContent: "기존 운영 기간에는 시각이 있습니다. 날짜로 다시 배포하면 두 날짜 모두 00시로 바뀝니다." })),
    value() {
      if (mode.value === "manifest") return null;
      if (mode.value === "off") return [];
      return Array.from(rows.children, row => row.read());
    },
  };
}

const fileUrl = (pack, path) => `/api/pack-file?dir=${encodeURIComponent(pack.dir)}&path=${encodeURIComponent(path)}&t=${encodeURIComponent(TOKEN)}`;

function packStatus(current, local) {
  const newer = current && local && local.version > current.version;
  const text = !current ? "미배포" : newer ? "새 버전" : "배포됨";
  const version = "v" + (current ?? local).version + (newer ? " → v" + local.version : "");
  return [el("span", { class: "version", textContent: version }),
    el("span", { class: "state " + (!current ? "" : newer ? "update" : "live"), textContent: text })];
}

function fileDetails(pack) {
  const details = el("details", {}, el("summary", {
    textContent: `v${pack.version} 구성 · 파일 ${pack.assets}개 · ${kb(pack.bytes)}`,
  }));
  details.addEventListener("toggle", () => {
    if (details.open && details.children.length === 1) details.append(...packContents(pack), el("div", { class: "meta", textContent: pack.dir }));
  });
  return details;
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

let packBusy = false;
let pendingCheck = null;
let packProgress = null;
const packSteps = {
  build: "팩 검사 및 묶기", file: "팩 파일 확인 및 전송", period: "공개 기간 확인",
  catalog: "서버 목록 갱신", download: "파일 이어받기 확인", verify: "서버 목록 최종 대조",
};

function startPackProgress(pack, first, dryRun) {
  const steps = first === "period" ? ["period", "catalog"] : ["file", "catalog"];
  if (first === "build") steps.unshift("build");
  if (!dryRun) {
    if (first !== "period") steps.push("download");
    steps.push("verify");
  }
  packMessage("");
  const start = performance.now();
  const tick = () => {
    const seconds = Math.floor((performance.now() - start) / 1000);
    $("packElapsed").textContent = `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")} 경과`;
  };
  tick();
  const row = [...$("packList").children].find(item => item.dataset.pack === pack.id);
  const badge = row.querySelector("summary .state");
  const label = dryRun ? "배포 연습 중" : "배포 중";
  const running = el("span", { class: "state update", textContent: label });
  badge.replaceWith(running);
  packProgress = { id: crypto.randomUUID(), steps, index: -1, timer: setInterval(tick, 1000),
    restoreBadge: () => running.replaceWith(badge) };
  const title = row.querySelector(".pack-name strong").textContent;
  $("packProgressTitle").textContent = `${title} v${pack.version} · ${label}`;
  $("packBar").setAttribute("aria-valuemax", steps.length);
  $("packProgress").hidden = false;
  advancePackStep(first);
  $("packProgress").scrollIntoView({ block: "nearest" });
}

function advancePackStep(stage) {
  const { steps, index } = packProgress;
  const next = steps.indexOf(stage);
  if (next <= index) return; // 늦게 도착한 상태 응답으로 이전 단계에 돌아가지 않는다.
  packProgress.index = next;
  const label = `${next + 1}/${steps.length}단계 · ${packSteps[stage]}`;
  $("packStep").textContent = label;
  const bar = $("packBar");
  bar.setAttribute("aria-valuenow", next);
  bar.setAttribute("aria-valuetext", label);
  bar.replaceChildren(...steps.map((_, i) => el("span", { class: i < next ? "done" : i === next ? "running" : "" })));
}

function packMessage(message, style = "") {
  if (packProgress && !style) return;
  if (packProgress) {
    if (style === "bad") message = $("packStep").textContent + "\n" + message;
    message += " · " + $("packElapsed").textContent;
  }
  const out = $("packOut");
  out.hidden = !message;
  out.className = "out " + style;
  out.textContent = message;
  if (message && !$("packs").hidden) out.scrollIntoView({ block: "nearest" });
}

function clearPreview() {
  lastBuild = null;
  $("previewData").hidden = true;
  $("previewData").open = false;
  $("publishPack").hidden = true;
  $("publishPack").onclick = null;
}

async function packAction(work) {
  if (packBusy) return;
  packBusy = true;
  const controls = ["packList", "publishPack", "reloadPacks"].map($);
  for (const control of controls) control.inert = true;
  try {
    await work();
  } catch (error) {
    packMessage((pendingCheck ? "전송 후 서버 확인 대기 중입니다. 새로 읽어 주세요. " : "작업 실패 · ") + error.message, "bad");
  } finally {
    if (packProgress) {
      clearInterval(packProgress.timer);
      packProgress.restoreBadge();
      packProgress = null;
      $("packProgress").hidden = true;
    }
    for (const control of controls) control.inert = false;
    packBusy = false;
    refreshState();
  }
}

function loadPacks() {
  return packAction(readPacks);
}

async function readPacks() {
  clearPreview();
  packMessage("서버 목록 확인 중…");
  const data = await api("GET", "/api/packs");
  if (typeof data.dryRun !== "boolean") {
    // 이전 콘솔 프로세스에서도 연습을 실제 배포로 안내하지 않는다.
    data.dryRun = (await api("GET", "/api/state")).dryRun;
  }
  const { dryRun, catalogHash: baseCatalogHash } = data;
  $("packHint").textContent = dryRun ? "연습 전용입니다. 서버에는 반영되지 않습니다."
    : "날짜 지정 시 한국 시간 00시 기준 · 종료일 미포함";
  const live = data.catalog?.packs;
  const ready = Array.isArray(live) && (dryRun === true || (dryRun === false && baseCatalogHash));
  if (!ready) {
    const list = $("packList");
    list.replaceChildren();
    for (const id of new Set(data.local?.filter(p => p.preview).map(p => p.id))) {
      const versions = data.local.filter(p => p.id === id && p.preview).sort((a, b) => b.version - a.version);
      const row = el("details", { class: "event-row" }, el("summary", {}, el("span", {
        textContent: versions[0].title + " · 로컬 미리보기" })));
      if (typeof attachPackPreview === "function") attachPackPreview(row, versions);
      list.append(row);
    }
    throw new Error(data.catalogError || "새 운영 콘솔에서 서버 목록을 다시 읽어 주세요.");
  }

  renderPacks(data);
  if (!pendingCheck) return packMessage("");
  if (pendingCheck.hash !== baseCatalogHash) {
    packMessage("전송 후 서버 목록과 일치하지 않습니다. 새로 읽어 배포 상태를 확인해 주세요.", "bad");
    return;
  }
  const { name, status, warning } = pendingCheck;
  pendingCheck = null;
  packMessage(`${name} · ${status} · 서버 목록 확인 완료${warning}`, warning ? "practice" : "good");
}

function renderPacks({ dryRun, catalogHash: baseCatalogHash, catalog: { packs: live }, local }) {
  const action = (label, handler, style = "primary") => el("button", {
    class: style, textContent: label + (dryRun ? " 연습" : ""), onclick: () => packAction(handler),
  });
  const confirm = (label, detail) => confirmDialog(`${detail}\n\n${dryRun
    ? "연습이므로 운영 서버에는 반영되지 않습니다."
    : "운영 서버에 반영되며 모든 사용자에게 적용됩니다."}`, label + (dryRun ? " 연습" : ""));
  const deploy = async (pack, editor, periodOnly) => {
    const schedule = editor.value();
    if (periodOnly && JSON.stringify(schedule) === JSON.stringify(pack.schedule ?? null)) {
      clearPreview();
      return packMessage("이미 적용된 공개 설정입니다. 변경 사항이 없습니다.");
    }
    const name = `${pack.id} v${pack.version}`;
    const label = periodOnly ? "기간 배포" : "배포";
    if (!await confirm(label, `${name} · ${label}\n${periodText(schedule, pack.windows)}`)) return;
    clearPreview();
    startPackProgress(pack, periodOnly ? "period" : "build", dryRun);
    if (periodOnly) {
      const result = await api("POST", "/api/packs/schedule", { id: pack.id, schedule, baseCatalogHash, progressId: packProgress.id });
      await verifyPublication(result, name + " 기간");
    } else {
      await publishBuild(await build(pack, schedule, baseCatalogHash));
    }
  };

  const files = local.filter(p => !p.error).sort((a, b) => b.version - a.version);
  const active = p => p.schedule?.some(s => Date.parse(s.from) <= Date.now() && Date.now() < Date.parse(s.to));
  const ids = new Set([...live.filter(active), ...live, ...files].map(p => p.id));
  const list = $("packList");
  list.replaceChildren();
  for (const id of ids) {
    const entry = live.find(p => p.id === id);
    const versions = files.filter(p => p.id === id);
    const latest = versions[0];
    const image = entry && latest?.version < entry.version ? null : latest;
    const cover = image?.cover ? el("img", { class: "cover", src: fileUrl(image, image.cover), alt: "" })
      : el("span", { class: "cover empty", textContent: id[0].toUpperCase() });
    const dates = entry?.schedule == null ? "기본 · " + (windowText((entry ?? latest).windows) || "팩 규칙")
      : !entry.schedule.length ? "공개 중지" : (expired(entry.schedule) ? "종료 · " : "") +
        entry.schedule.map(s => `${koreaDay(s.from)} ~ ${koreaDay(s.to)}`).join(", ");
    const [version, status] = packStatus(entry, latest);
    const title = el("span", { class: "pack-name" }, el("strong", { textContent: latest?.title || id }), version);
    const body = el("div", { class: "card-body" });
    for (const pack of versions) {
      if (entry && entry.version >= pack.version) continue;
      const defaults = expired(entry?.schedule);
      const editor = scheduleEditor(defaults ? null : entry?.schedule, pack.windows);
      const controls = el("div", {}, editor.node, el("div", { class: "row" },
        el("button", { textContent: "검사 및 미리보기", onclick: () => packAction(() =>
          previewPack(pack, editor.value(), baseCatalogHash, dryRun, confirm)) }),
        action(`v${pack.version} 배포`, () => deploy(pack, editor, false))));
      if (defaults) controls.prepend(el("p", { class: "meta", textContent: "기존 공개 기간이 끝나 새 버전의 기본 기간을 선택했습니다." }));
      body.append(pack === latest ? controls : el("details", {}, el("summary", { textContent: `v${pack.version} 배포 설정` }), controls));
    }
    if (entry) {
      const editor = scheduleEditor(entry.schedule, entry.windows);
      const meta = [entry.id, entry.archive && kb(entry.archive.bytes),
        entry.updatedAt && `배포일 ${koreaDay(entry.updatedAt)}`].filter(Boolean).join(" · ");
      const controls = el("div", {}, editor.node, el("div", { class: "row" },
        action(`v${entry.version} 기간 배포`, () => deploy(entry, editor, true))));
      body.append(latest && latest.version > entry.version
        ? el("details", {}, el("summary", { textContent: `배포된 v${entry.version} 기간 수정` }), controls) : controls);
      body.append(el("details", {}, el("summary", { textContent: "배포 정보 및 내리기" }),
        el("p", { class: "meta", textContent: meta }),
        action("내리기", async () => {
          if (!await confirm("내리기", `${entry.id} v${entry.version}을 목록에서 내립니다. 이미 받은 파일은 기기에 남습니다.`)) return;
          clearPreview();
          packMessage("목록에서 내리는 중…");
          const result = await api("POST", "/api/packs/withdraw", { id: entry.id, baseCatalogHash });
          await verifyPublication(result, entry.id, "내림");
        }, "danger")));
    }
    body.append(...versions.map(fileDetails));
    const item = el("details", { class: "event-row" },
      el("summary", {}, cover, title, el("span", { class: "pack-detail", textContent: dates }), status), body);
    item.dataset.pack = id;
    if (typeof attachPackPreview === "function") attachPackPreview(item, versions);
    list.append(item);
  }
  for (const pack of local.filter(p => p.error)) list.append(el("p", { class: "bad", textContent: `${pack.dir} · ${pack.error}` }));
  if (!list.childElementCount) list.textContent = "표시할 이벤트팩이 없습니다.";
}

function periodText(schedule, windows) {
  if (schedule == null) return `기본 기간 · ${windowText(windows) || "매니페스트 기준"}`;
  return describe(schedule) + (schedule.length ? "\n날짜 지정 시 한국 시간 00시 기준 · 종료일 미포함" : "");
}

async function build(pack, schedule, baseCatalogHash) {
  clearPreview();
  packMessage("묶는 중…");
  return api("POST", "/api/packs/build", { dir: pack.dir, schedule, baseCatalogHash });
}

async function publishBuild(built) {
  clearPreview();
  advancePackStep("file");
  const result = await api("POST", "/api/packs/publish", { buildId: built.buildId, progressId: packProgress.id });
  await verifyPublication(result, `${built.entry.id} v${built.entry.version}`);
}

async function verifyPublication(result, name, status = "배포됨") {
  if (result.dryRun) return packMessage(`${name} · 연습 완료. 서버에 반영하지 않았습니다.`, "practice");
  const warning = result.check && !result.check.ok ? "\n파일 이어받기 확인 실패 · 다운로드 상태를 확인해 주세요." : "";
  pendingCheck = { name, status, warning, hash: result.catalogHash };
  if (packProgress) advancePackStep("verify");
  await readPacks();
}

function settingsChanged() {
  if (pendingCheck) return;
  if (!lastBuild) return packMessage("");
  clearPreview();
  packMessage("공개 설정이 달라졌습니다. 다시 묶어 주세요.");
}
$("packs").addEventListener("input", event => {
  if (!event.target.closest(".season-preview")) settingsChanged();
});
$("reloadPacks").addEventListener("click", loadPacks);

async function previewPack(pack, schedule, baseCatalogHash, dryRun, confirm) {
  const built = await build(pack, schedule, baseCatalogHash);
  const { entry } = built;
  lastBuild = built;
  const period = periodText(entry.schedule, entry.windows);
  packMessage(`검사 완료 · ${entry.id} v${entry.version} · ${kb(entry.archive.bytes)}\n${period}`);
  $("previewData").querySelector("pre").textContent = JSON.stringify(built.catalogAfter, null, 2);
  $("previewData").hidden = false;
  const button = $("publishPack");
  button.hidden = false;
  button.textContent = dryRun ? "미리 본 팩 배포 연습" : "미리 본 팩 배포";
  button.onclick = () => packAction(async () => {
    if (lastBuild !== built || !await confirm("배포", `${entry.id} v${entry.version}\n${period}`)) return;
    startPackProgress(pack, "file", dryRun);
    await publishBuild(built);
  });
}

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
      ? (key.kind === "reports" ? "이 Mac에서 제보·로그 조회에만 사용" : "이 맥 크레딧 동기화에만 사용(서버·앱 미전송)")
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
      ...groups.flatMap((group) => [
        ...(groups.length > 1 ? [el("h3", { textContent: group })] : []),
        ...keys.filter((key) => key.group === group).map(keyCard),
      ])];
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
$("configForm").addEventListener("input", event => { event.currentTarget.dataset.edited = "1"; });
$("configForm").addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = event.target;
  try {
    await api("POST", "/api/config", { host: form.host.value, bucket: form.bucket.value, wranglerConfig: form.wranglerConfig.value });
    delete form.dataset.edited;
    await refreshState(); loadNotices(); loadKeys();
  } catch (error) { $("configErrors").replaceChildren(...error.message.split("\n").map((text) => el("li", { textContent: text }))); }
});

// ---- 도시팩 ----
let cityPreview, cityCatalog, pendingCities;
let cityBusy = false;

function cityMessage(message, style = "") {
  const out = $("cityResult");
  out.hidden = !message;
  out.className = "out " + style;
  out.textContent = message;
}
function selectedCities() {
  return [...$("cityList").querySelectorAll("input:checked")].map(input => input.value);
}
function syncCities() {
  const total = $("cityList").querySelectorAll("input:enabled").length;
  const n = selectedCities().length;
  $("allCities").disabled = !total;
  $("allCities").checked = n > 0 && n === total;
  $("allCities").indeterminate = n > 0 && n < total;
  $("buildCities").disabled = !n;
  $("buildCities").textContent = n ? `${n}개 도시 검사` : "선택 검사";
  cityPreview = null;
  $("publishCities").hidden = true;
  if (!pendingCities) cityMessage("");
}
$("cityList").addEventListener("change", syncCities);
$("allCities").addEventListener("change", event => {
  for (const input of $("cityList").querySelectorAll("input:enabled")) input.checked = event.target.checked;
  syncCities();
});

async function cityAction(work) {
  if (cityBusy) return;
  cityBusy = true;
  $("tripPacks").inert = true;
  try {
    await work();
  } catch (error) {
    cityMessage((pendingCities ? "전송 후 확인 대기 중입니다. 새로 읽어 주세요. " : "작업 실패 · ") + error.message, "bad");
  } finally {
    $("tripPacks").inert = false;
    cityBusy = false;
    refreshState();
  }
}
function loadCities() { return cityAction(readCities); }
async function readCities() {
  $("cityList").replaceChildren();
  syncCities();
  cityMessage("도시 목록 확인 중…");
  cityCatalog = await api("GET", "/api/trip-packs");
  const { local, packs, dryRun, catalogHash } = cityCatalog;
  if (!catalogHash || typeof dryRun !== "boolean") throw new Error("운영 콘솔을 다시 열어 주세요.");
  $("cityHint").textContent = dryRun ? "연습용 빈 목록입니다. 서버에는 반영되지 않습니다." : "선택한 도시만 검사하고 변경된 도시만 배포합니다.";
  const cities = new Set([...local, ...packs].map(p => p.city));
  for (const city of cities) {
    const pack = local.find(p => p.city === city);
    const live = packs.find(p => p.city === city);
    const item = pack?.error ? live : pack ?? live;
    const check = el("input", { type: "checkbox", value: city, disabled: !pack || !!pack.error || pack.version < live?.version });
    const [version, status] = item ? packStatus(live, item) : [null, el("span", { class: "bad", textContent: "오류" })];
    const detail = pack?.error || (!pack ? "서버에만 있음" : pack.version < live?.version ?
      `Mac v${pack.version} · 이전 버전` : `장소 ${pack.count.toLocaleString()}곳`);
    $("cityList").append(el("label", { class: "city-row" }, check,
      el("span", { class: "pack-name" }, el("strong", { textContent: item?.nameKo ?? city }), version),
      el("span", { class: "pack-detail", textContent: detail }), status));
  }
  syncCities();
  if (!cities.size) cityMessage("표시할 도시팩이 없습니다.");
  if (!pendingCities) return;
  if (pendingCities.hash !== catalogHash) return cityMessage("전송 후 서버 목록과 일치하지 않습니다. 다시 확인하세요.", "bad");
  cityMessage(`${pendingCities.count}개 도시 배포됨 · 서버 목록 확인 완료. 검색 색인은 별도로 갱신하세요.`, "good");
  pendingCities = null;
}

$("reloadCities").addEventListener("click", loadCities);
$("buildCities").addEventListener("click", () => cityAction(async () => {
  syncCities();
  cityMessage("장소와 파일 검사 중…");
  cityPreview = await api("POST", "/api/trip-packs/build", {
    cities: selectedCities(), baseCatalogHash: cityCatalog.catalogHash,
  });
  const { changes, dryRun } = cityPreview;
  if (!changes.length) return cityMessage("검사 완료 · 변경된 도시가 없습니다.");
  cityMessage(changes.map(p => `${p.nameKo} v${p.version} · 장소 ${p.count}곳 · ${kb(p.archive.bytes)}`).join("\n"));
  $("publishCities").textContent = `${changes.length}개 도시 배포${dryRun ? " 연습" : ""}`;
  $("publishCities").hidden = false;
  $("publishCities").scrollIntoView({ block: "nearest" });
}));
$("publishCities").addEventListener("click", () => cityAction(async () => {
  const { buildId, changes, dryRun } = cityPreview;
  const summary = changes.map(p => p.nameKo + " v" + p.version).join(", ");
  if (!await confirmDialog(summary + "\n" + (dryRun ? "실제 전송 없이 연습합니다." :
    "이 도시만 운영 목록에 반영합니다. 다른 도시는 그대로 유지합니다."), dryRun ? "연습" : "배포")) return;
  syncCities();
  cityMessage("도시팩 배포 중…");
  const result = await api("POST", "/api/trip-packs/publish", { buildId, confirm: true });
  if (result.dryRun) return cityMessage("연습 완료 · 서버에 반영하지 않았습니다.", "practice");
  pendingCities = { count: result.count, hash: result.catalogHash };
  await readCities();
}));

showTab(tabs.find(tab => tab.dataset.tab === location.hash.slice(1)) ?? packTab);
refreshState();
setInterval(refreshState, 3000);
