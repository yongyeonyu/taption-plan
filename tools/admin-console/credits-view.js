// CRD1128A01 1-4: 「크레딧·사용량」 탭이 그릴 내용을 만드는 순수 함수들(usage-view.js와 같은 방식). DOM을 만지지 않아 Node 시험에서도 돈다.
// 브라우저에서는 app.js보다 먼저 읽혀 `CreditsView`로 쓰인다. 서버가 준 값은 글자로만 다룬다. 모르는 값은 「확인 불가」로 두고 0으로 채우지 않는다.
(function (root) {
  const STATUS_LABEL = { blocked: "잠금", expiring: "만료임박", saver: "주의", warn: "주의", ok: "정상", unknown: "확인 불가" };
  const LEVEL = { blocked: "full", expiring: "warn", saver: "warn", warn: "warn", ok: "ok", unknown: "unknown" };
  const ZERO_LOCK_LABEL = { locked: "0원 과금 잠금 ✓", open: "초과 과금 열림", unknown: "0원 잠금 미확인" };
  const VERIFIED_LABEL = { console: "콘솔 확인", docs: "문서 확인", code: "코드 확인", stated: "제시값", unknown: "미확인" };
  const ALERT_LABEL = { warn: "주의(80%)", saver: "주의(95%)", blocked: "잠금(100%)", expiring: "만료 30일 안" };
  const SOURCE_LABEL = { provider: "공급자 실측", manual: "수동 입력", server: "서버" };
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
    const source = actual.source ? `${SOURCE_LABEL[actual.source] ?? actual.source}(${stamp(actual.asOf)})${actual.stale ? " · 오래됨" : ""}` : "";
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
      flagsText: (card.flags ?? []).map((flag) => (flag === "stale" ? "실측 7일 넘음" : flag === "manual" ? "수동 입력 포함" : flag)).join(" · "),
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

  const api = { STATUS_LABEL, ZERO_LOCK_LABEL, dDayText, summaryModel, cardModel, grantModel, timelineModel, alertModel, grantFromForm, snapshotFromForm };
  root.CreditsView = api;
  if (typeof module === "object" && module.exports) module.exports = api;
})(globalThis);
