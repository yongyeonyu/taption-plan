// CRD1128A01 1-4: 「크레딧·사용량」 탭이 그릴 내용을 만드는 순수 함수들(usage-view.js와 같은 방식). DOM을 만지지 않아 Node 시험에서도 돈다.
// 브라우저에서는 app.js보다 먼저 읽혀 `CreditsView`로 쓰인다. 서버가 준 값은 글자로만 다룬다. 모르는 값은 「확인 불가」로 두고 0으로 채우지 않는다.
(function (root) {
  const STATUS_LABEL = { blocked: "잠금", expiring: "만료임박", saver: "주의", warn: "주의", ok: "정상", unknown: "확인 불가" };
  const LEVEL = { blocked: "full", expiring: "warn", saver: "warn", warn: "warn", ok: "ok", unknown: "unknown" };
  const ZERO_LOCK_LABEL = { locked: "0원 과금 잠금 ✓", open: "초과 과금 열림", unknown: "0원 잠금 미확인" };
  const VERIFIED_LABEL = { console: "콘솔 확인", docs: "문서 확인", code: "코드 확인", stated: "제시값", unknown: "미확인" };
  const ALERT_LABEL = { warn: "주의(80%)", saver: "주의(95%)", blocked: "잠금(100%)", expiring: "만료 30일 안" };
  const SOURCE_LABEL = { provider: "공급자 실측", manual: "수동 입력", server: "서버(23:55 UTC 기준)" };
  const MODE_LABEL = { auto: "자동(auto)", normal: "보통 고정(normal)", saver: "절약 고정(saver)", on_device: "서버 AI 끔(on_device)" };
  const LEVER_LABEL = {
    server_ai_mode: "개입 강도",
    guard_warn_ratio: "주의 기준",
    guard_saver_ratio: "절약 기준",
    spend_day_cap_usd: "하루 지출 상한(USD)",
    azure_fallback: "Azure 보조 허용",
    spend_month_cap_usd: "월 지출 상한(USD)",
    credit_remaining_usd: "AWS 크레딧 잔액(USD)",
    credit_floor_usd: "크레딧 남길 몫(USD)",
  };
  const CREDIT_LEVER_KEYS = Object.keys(LEVER_LABEL);
  const VALID_MODES = new Set(["auto", "normal", "saver", "on_device"]);
  const PERIOD_LABEL = { total: "전체", month: "이번 달", day: "오늘" };
  const isNumber = (value) => typeof value === "number" && Number.isFinite(value);
  const num = (value, digits = 2) => (isNumber(value) ? value.toLocaleString("ko-KR", { maximumFractionDigits: digits }) : "");
  const money = (value, unit) => (unit === "usd" ? `$${num(value)}` : `${num(value, 0)} ${unit}`);
  const percent = (value) => `${num(Math.round(value * 1000) / 10, 1)}%`;
  const dDayText = (days) => (!isNumber(days) ? "" : days === 0 ? "D-Day" : days > 0 ? `D-${days}` : `D+${-days}(지남)`);
  /** 이 맥의 시간대로 `YYYY-MM-DD HH:mm`. */
  const stamp = (iso) => {
    const d = new Date(typeof iso === "string" ? iso : NaN);
    if (Number.isNaN(d.getTime())) return "";
    const two = (n) => String(n).padStart(2, "0");
    return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())} ${two(d.getHours())}:${two(d.getMinutes())}`;
  };

  /** 맨 위 줄: 이번 달 서버 AI $ / 상한 막대와 상태. */
  function summaryModel(ai) {
    if (!ai) return { text: "서버 AI 지출을 읽지 못했습니다(D1 없음).", bar: null, stateText: "" };
    const cap = isNumber(ai.capUsd) ? ai.capUsd : null;
    const ratio = cap && cap > 0 && isNumber(ai.spendUsd) ? ai.spendUsd / cap : null;
    // 2-1: 서버가 판정한 수준(level·pauseReason)을 그대로 보인다. 옛 서버는 그 칸이 없어 비율로 짐작한다.
    const paused = ai.pauseReason === "day" ? "정지(오늘 상한)" : ai.pauseReason === "mode" ? "정지(개입 강도 끔)" : "정지(기기 AI로)";
    const stateText = ai.effective === "on_device" ? paused
      : ai.effective === "saver" ? "절약 모드"
      : ai.level ? (ai.level === "warn" ? "주의" : "정상")
      : ratio !== null && ratio >= 0.95 ? "주의(95%)" : ratio !== null && ratio >= 0.8 ? "주의(80%)" : "정상";
    const lever = ai.mode && ai.mode !== "auto" ? ` · 개입 강도 ${ai.mode}` : "";
    const day = isNumber(ai.dayCapUsd) ? ` · 오늘 $${num(ai.dayUsd, 4)} / $${num(ai.dayCapUsd)}` : "";
    const today = ai.today ? `오늘 ${num(ai.today.calls, 0)}회(실패 ${num(ai.today.failed, 0)}) · $${num(ai.today.usd, 4)}${ai.today.unpricedCalls ? ` · 단가 모름 ${num(ai.today.unpricedCalls, 0)}회` : ""}` : "오늘 사용량: 표 없음";
    return {
      text: `${ai.month} 서버 AI $${num(ai.spendUsd, 4)} / $${num(cap)}${ai.capSource === "credit" ? "(크레딧 잔액 기준)" : ""} · ${today}`,
      bar: ratio === null ? null : { label: "이번 달 서버 AI 지출", now: ai.spendUsd, min: 0, max: cap, percent: Math.max(0, Math.min(100, Math.round(ratio * 1000) / 10)), level: ratio >= 1 ? "full" : ratio >= 0.8 ? "warn" : "ok" },
      stateText: stateText + lever + day,
    };
  }

  /** 크레딧 한 줄. */
  function grantModel(grant) {
    const actual = grant.actual ?? {};
    const amount = isNumber(grant.amount) ? money(grant.amount, grant.unit) : "금액 미확인";
    const measured = isNumber(actual.remaining) ? `남은 ${money(actual.remaining, grant.unit)}` : isNumber(actual.used) ? `${PERIOD_LABEL[grant.period] ?? ""} 쓴 ${money(actual.used, grant.unit)}` : "실측 없음";
    const source = actual.source ? `${SOURCE_LABEL[actual.source] ?? actual.source}(${stamp(actual.asOf)})${actual.stale ? " · 낡음" : ""}` : "";
    return {
      id: grant.id,
      title: grant.label,
      badge: { text: STATUS_LABEL[grant.status] ?? STATUS_LABEL.unknown, level: LEVEL[grant.status] ?? "unknown" },
      amountText: `${amount} · ${PERIOD_LABEL[grant.period] ?? grant.period} · ${VERIFIED_LABEL[grant.verified] ?? grant.verified}`,
      measuredText: source ? `${measured} · ${source}` : measured,
      percentText: isNumber(grant.percent) ? `쓴 비율 ${percent(grant.percent)}` : "쓴 비율 확인 불가",
      expiryText: grant.expiresOn ? `만료 ${grant.expiresOn} ${dDayText(grant.dDay)}` : "만료일 미확인",
      zeroLockText: `${ZERO_LOCK_LABEL[grant.zeroLock] ?? ZERO_LOCK_LABEL.unknown}${grant.zeroLockCheckedOn ? `(${grant.zeroLockCheckedOn})` : ""}`,
    };
  }

  /** 서비스 카드 하나. */
  function cardModel(card) {
    const estimate = card.estimate && isNumber(card.estimate.used) ? `D1 실시간: 이번 달 서버 AI $${num(card.estimate.used, 4)}` : null;
    const forecast = card.forecast?.exhaustsOn || isNumber(card.forecast?.unusedAtExpiry)
      ? `예상: ${card.forecast.exhaustsOn ? `${card.forecast.exhaustsOn} 소진` : "소진 없음"}${isNumber(card.forecast.unusedAtExpiry) ? ` · 만료 때 $${num(card.forecast.unusedAtExpiry)} 남음` : ""}` : null;
    return {
      service: card.service,
      title: card.title,
      badge: { text: STATUS_LABEL[card.status] ?? STATUS_LABEL.unknown, level: LEVEL[card.status] ?? "unknown" },
      remainingText: isNumber(card.remainingPercent) ? `잔여 ${percent(card.remainingPercent)}` : "잔여율 확인 불가",
      estimateText: estimate,
      driftText: isNumber(card.drift) ? `실측과 차이 $${num(card.drift, 4)}` : null,
      forecastText: forecast,
      flagsText: (card.flags ?? []).map((flag) => (flag === "stale" ? "낡음(갱신 필요)" : flag === "manual" ? "수동 입력 포함" : flag === "server" ? "23:55 UTC 기준" : flag)).join(" · "),
      grants: (card.grants ?? []).map(grantModel),
    };
  }

  /** 만료 타임라인: 30일 안은 강조. */
  function timelineModel(timeline) {
    return (Array.isArray(timeline) ? timeline : []).map((row) => ({
      grantId: row.grantId, text: `${row.expiresOn} · ${dDayText(row.dDay)}`, soon: isNumber(row.dDay) && row.dDay <= 30,
      zeroLockText: ZERO_LOCK_LABEL[row.zeroLock] ?? ZERO_LOCK_LABEL.unknown,
    }));
  }

  function alertModel(alert) {
    return { key: `${alert.grantId}|${alert.periodKey}|${alert.level}`, text: `${alert.grantId} · ${ALERT_LABEL[alert.level] ?? alert.level} · ${alert.periodKey} · 처음 ${stamp(alert.firstAt)}`, ack: { grantId: alert.grantId, periodKey: alert.periodKey, level: alert.level } };
  }

  /** 크레딧 입력 칸(글자) → 서버 `PUT /admin/credits/grants` 한 줄. 빈 칸은 null. 틀리면 { error }. */
  function grantFromForm(form) {
    const text = (key) => String(form[key] ?? "").trim();
    const amountText = text("amount");
    const amount = amountText === "" ? null : Number(amountText.replace(/,/g, ""));
    if (amount !== null && (!Number.isFinite(amount) || amount < 0)) return { error: "금액은 0 이상 숫자" };
    const out = { id: text("id"), service: text("service"), label: text("label"), kind: text("kind"), amount, unit: text("unit"), period: text("period"), verified: text("verified"), zeroLock: text("zeroLock") || "unknown" };
    if (!/^[a-z0-9_:.-]{1,64}$/.test(out.id)) return { error: "id는 소문자·숫자·_:.-" };
    if (!/^[a-z0-9_]{1,32}$/.test(out.service)) return { error: "서비스는 소문자·숫자·_" };
    if (!out.label) return { error: "이름을 넣으세요" };
    for (const key of ["expiresOn", "zeroLockCheckedOn", "resetZone", "note"]) out[key] = text(key) || null;
    return { value: out };
  }

  /** 수동 실측 칸 → 서버 snapshots 한 줄. observedAt은 부르는 쪽 시계. */
  function snapshotFromForm(form, now) {
    const value = Number(String(form.value ?? "").replace(/,/g, "").trim());
    if (String(form.value ?? "").trim() === "" || !Number.isFinite(value)) return { error: "값은 숫자" };
    const day = String(form.day ?? "").trim();
    if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) return { error: "날짜는 YYYY-MM-DD" };
    return { value: { grantId: String(form.grantId ?? ""), metric: form.metric === "used" ? "used" : "remaining", day, source: "manual", value, unit: String(form.unit ?? ""), observedAt: now } };
  }

  /** 2-1 나머지: 「개입 강도 · 지출 보호」 레버 폼 검사 + 변경 전후 미리보기 목록. */
  function leverFromForm(form, current = {}) {
    const patch = {};
    const mode = String(form.server_ai_mode ?? "").trim();
    if (!VALID_MODES.has(mode)) return { error: "개입 강도는 auto·normal·saver·on_device 중 하나" };
    patch.server_ai_mode = mode;

    const warn = Number(String(form.guard_warn_ratio ?? "").trim());
    if (!Number.isFinite(warn) || warn < 0.5 || warn > 0.95) return { error: "주의 기준은 0.5~0.95 사이 숫자" };
    patch.guard_warn_ratio = Number(warn.toFixed(2));

    const saver = Number(String(form.guard_saver_ratio ?? "").trim());
    if (!Number.isFinite(saver) || saver < 0.8 || saver > 1) return { error: "절약 기준은 0.8~1.0 사이 숫자" };
    if (patch.guard_warn_ratio >= saver) return { error: "주의 기준은 절약 기준보다 작아야 합니다" };
    patch.guard_saver_ratio = Number(saver.toFixed(2));

    const dayRaw = String(form.spend_day_cap_usd ?? "").trim();
    if (dayRaw === "") patch.spend_day_cap_usd = null;
    else {
      const dayCap = Number(dayRaw.replace(/,/g, ""));
      if (!Number.isFinite(dayCap) || dayCap < 0 || dayCap > 1000) return { error: "하루 지출 상한은 0~1000 USD(또는 비움)" };
      patch.spend_day_cap_usd = Number(dayCap.toFixed(2));
    }

    patch.azure_fallback = form.azure_fallback === true || form.azure_fallback === "true";

    if (form.spend_month_cap_usd !== undefined) {
      const monthCap = Number(String(form.spend_month_cap_usd).replace(/,/g, "").trim());
      if (!Number.isFinite(monthCap) || monthCap < 0 || monthCap > 100000) return { error: "월 지출 상한은 0~100000 USD" };
      patch.spend_month_cap_usd = Number(monthCap.toFixed(2));
    }
    if (form.credit_remaining_usd !== undefined) {
      const remRaw = String(form.credit_remaining_usd ?? "").trim();
      if (remRaw === "") patch.credit_remaining_usd = null;
      else {
        const rem = Number(remRaw.replace(/,/g, ""));
        if (!Number.isFinite(rem) || rem < 0 || rem > 10_000_000) return { error: "AWS 크레딧 잔액은 0 이상 USD(또는 비움)" };
        patch.credit_remaining_usd = Number(rem.toFixed(2));
      }
    }
    if (form.credit_floor_usd !== undefined) {
      const floor = Number(String(form.credit_floor_usd).replace(/,/g, "").trim());
      if (!Number.isFinite(floor) || floor < 0 || floor > 100000) return { error: "크레딧 남길 몫은 0~100000 USD" };
      patch.credit_floor_usd = Number(floor.toFixed(2));
    }

    const fmt = (key, val) => {
      if (val === null || val === undefined || val === "") return "없음(비움)";
      if (key === "server_ai_mode") return MODE_LABEL[val] ?? String(val);
      if (key === "azure_fallback") return val ? "켬" : "끔";
      if (key.endsWith("_usd")) return `$${num(Number(val), 2)}`;
      return String(val);
    };
    const changes = [];
    for (const key of CREDIT_LEVER_KEYS) {
      if (!(key in patch)) continue;
      const before = current?.[key] ?? null;
      const after = patch[key];
      if (before !== after) changes.push({ key, label: LEVER_LABEL[key], before: fmt(key, before), after: fmt(key, after) });
    }
    return { patch, changes };
  }

  function leverConfirmText(changes) {
    if (!Array.isArray(changes) || !changes.length) return "바뀐 값이 없습니다.";
    const lines = changes.map((c) => `- ${c.label}: ${c.before} → ${c.after}`);
    return `서버 AI 개입 강도·지출 보호 레버를 바꿉니다. 모든 사용자에게 바로 적용됩니다.\n\n${lines.join("\n")}\n\n저장할까요?`;
  }

  /** 2-4: AWS 실측 기반 잔액 제안 배너 모델. 낡은 실측(48시간 초과)은 정지를 풀지 않으므로 제안 버튼을 열지 않는다. */
  function suggestionModel(suggestion) {
    if (!suggestion) return { available: false, blockedByStale: false, amount: null, text: null };
    if (suggestion.blockedByStale) {
      return {
        available: false, blockedByStale: true, amount: null,
        text: "AWS 공급자 실측이 48시간을 넘어 「낡음」 상태입니다. 낡은 실측은 정지를 풀지 않으므로 「지금 동기화」로 새로 읽거나 콘솔 확인 후 수동 입력하세요.",
      };
    }
    if (!isNumber(suggestion.creditRemainingUsd)) return { available: false, blockedByStale: false, amount: null, text: null };
    const same = isNumber(suggestion.currentCreditRemainingUsd) && Math.abs(suggestion.currentCreditRemainingUsd - suggestion.creditRemainingUsd) < 0.005;
    const asOf = suggestion.asOf ? ` (${stamp(suggestion.asOf)})` : "";
    return {
      available: !same,
      blockedByStale: false,
      amount: suggestion.creditRemainingUsd,
      text: same
        ? `AWS 공급자 실측 잔액 $${num(suggestion.creditRemainingUsd, 2)}${asOf} — 현재 레버와 같습니다.`
        : `AWS 공급자 실측 잔액 $${num(suggestion.creditRemainingUsd, 2)}${asOf} — 「제안 잔액 적용」을 눌러 확인 후 저장할 수 있습니다.`,
    };
  }

  /** 2-3: 공급자 동기화 결과 한 줄 요약. */
  function syncSummaryText(result) {
    if (!result) return "";
    if (!result.ok) return `동기화 실패: ${result.message ?? result.reason ?? "오류"}`;
    const parts = (result.results ?? []).map((r) => `${r.label}: ${r.status === "ok" ? `${r.count}건` : r.status === "skipped" ? "건너뜀" : r.status === "unsupported" ? "미지원" : "실패"}`);
    const prefix = result.dryRun ? "[연습] " : "";
    const notified = result.notified?.length ? ` · 맥 알림 ${result.notified.length}건` : "";
    return `${prefix}전송 ${result.sentCount ?? 0}건 (${parts.join(" / ")})${notified}`;
  }

  const api = {
    STATUS_LABEL, ZERO_LOCK_LABEL, MODE_LABEL, CREDIT_LEVER_KEYS,
    dDayText, summaryModel, cardModel, grantModel, timelineModel, alertModel,
    grantFromForm, snapshotFromForm, leverFromForm, leverConfirmText, suggestionModel, syncSummaryText,
  };
  root.CreditsView = api;
  if (typeof module === "object" && module.exports) module.exports = api;
})(globalThis);
