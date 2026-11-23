// API1124A01: 「API 사용량」 탭이 그릴 내용을 만드는 순수 함수들. DOM을 만지지 않아 Node 시험(server.test.mjs)에서도 그대로 돈다.
// 브라우저에서는 app.js보다 먼저 읽혀 `UsageView`로 쓰인다. 서버가 준 값은 글자로만 다루고 키·토큰은 다루지 않는다.
(function (root) {
  const STATUS_LABEL = { ok: "정상", warn: "경고", full: "소진", unknown: "확인 불가", unconnected: "미연결", absent: "아직 없음" };
  const SOURCE_LABEL = { server: "서버 실측", device: "기기 보고", provider: "공급자 화면", unconnected: "미연결", absent: "아직 없음" };
  const isNumber = (value) => typeof value === "number" && Number.isFinite(value);
  const fmt = (value) => (isNumber(value) ? value.toLocaleString("ko-KR") : "");

  /** `3 / 5,000` · `41(한도 미확인)` · 값이 없으면 null. */
  function ratioText(used, limit) {
    if (!isNumber(used)) return null;
    return isNumber(limit) ? `${fmt(used)} / ${fmt(limit)}` : `${fmt(used)}(한도 미확인)`;
  }

  /** 프로그레스 바. 한도와 쓴 수를 둘 다 알 때만. 색은 80%부터 주황(warn), 100%는 빨강(full) — 글자 배지를 함께 쓴다. */
  function barOf(label, used, limit) {
    if (!isNumber(used) || !isNumber(limit) || limit <= 0) return null;
    const ratio = used / limit;
    return { label, now: used, min: 0, max: limit, percent: Math.max(0, Math.min(100, Math.round(ratio * 1000) / 10)), level: ratio >= 1 ? "full" : ratio >= 0.8 ? "warn" : "ok" };
  }

  /** 한 줄(row)을 카드 하나로. */
  function cardModel(row) {
    const status = STATUS_LABEL[row.status] ? row.status : "unknown";
    const today = ratioText(row.used?.today, row.limit?.today);
    const total = isNumber(row.limit?.total) || isNumber(row.used?.total) ? ratioText(row.used?.total, row.limit?.total) : null;
    const remaining = row.remaining?.today;
    return {
      id: row.id,
      title: row.label,
      provider: row.provider,
      source: SOURCE_LABEL[row.source] ?? "",
      usageText: today ? `오늘 ${today} ${row.unit}` : isNumber(row.limit?.today) ? `오늘 쓴 수: 확인 불가 · 한도 ${fmt(row.limit.today)} ${row.unit}` : "오늘 쓴 수: 확인 불가",
      totalText: total ? `누적 ${total} ${row.unit}` : null,
      bar: barOf(`${row.label} 오늘 사용량`, row.used?.today, row.limit?.today),
      remainingText: isNumber(remaining) ? `남은 ${fmt(remaining)}` : null,
      badge: { text: STATUS_LABEL[status], level: status },
      extraBadge: typeof row.badge === "string" && row.badge ? row.badge : null,
      configuredText: row.configured === false ? "서버에 키 없음" : null,
      parts: (Array.isArray(row.parts) ? row.parts : []).map((part) => {
        const text = ratioText(part.used, part.limit);
        const tail = part.source === "device" && isNumber(part.devices) && part.devices > 0
          ? ` · 기기 ${fmt(part.devices)}대 보고${part.reportedAt ? ` · 마지막 ${part.reportedAt}` : ""}` : "";
        return { label: part.label, text: `${text ?? "확인 불가"}${tail}`, bar: barOf(part.label, part.used, part.limit) };
      }),
      note: row.note ?? "",
      where: `확인하는 곳: ${row.where ?? ""}`,
    };
  }

  /** 맨 위 요약 한 줄: 실측 N종 · 확인 불가 M종 · 미연결 K종. 숫자를 실제로 보여 주는 줄만 실측으로 센다. */
  function summary(rows) {
    let measured = 0, unknown = 0, unconnected = 0;
    for (const row of Array.isArray(rows) ? rows : []) {
      if (row.status === "unconnected" || row.status === "absent") unconnected++;
      else if (isNumber(row.used?.today)) measured++;
      else unknown++;
    }
    return { measured, unknown, unconnected, text: `실측 ${measured}종 · 확인 불가 ${unknown}종 · 미연결 ${unconnected}종` };
  }

  /** 「API 키」 탭의 「오늘 쓴 수」: 같은 응답에서 읽는다. ref = { counter } | { api }. 값이 없으면 null(화면은 지금 문구를 유지). */
  function keyUsageText(ref, usage) {
    if (!ref || !usage || usage.ok === false) return null;
    if (ref.counter) {
      const counter = (usage.counters ?? []).find((entry) => entry.name === ref.counter);
      return counter ? ratioText(counter.count, counter.limit) : null;
    }
    const row = (usage.rows ?? []).find((entry) => entry.id === ref.api);
    return row ? ratioText(row.used?.today, row.limit?.today) : null;
  }

  /**
   * 탭이 보일 때만 intervalMs마다 다시 읽는다. 탭이 숨거나 창이 비활성이면 멈춘다.
   * sync()를 탭 전환·visibilitychange·focus·blur 때 부른다.
   */
  function createRefresher({ load, isVisible, setTimer = setInterval, clearTimer = clearInterval, intervalMs = 60_000 }) {
    let timer = null;
    const stop = () => { if (timer !== null) { clearTimer(timer); timer = null; } };
    const tick = () => { if (isVisible()) load(); else stop(); };
    return {
      sync() {
        if (!isVisible()) return stop();
        if (timer === null) { load(); timer = setTimer(tick, intervalMs); }
      },
      stop,
      get running() { return timer !== null; },
    };
  }

  const api = { STATUS_LABEL, SOURCE_LABEL, fmt, ratioText, cardModel, summary, keyUsageText, createRefresher };
  root.UsageView = api;
  if (typeof module === "object" && module.exports) module.exports = api;
})(globalThis);
