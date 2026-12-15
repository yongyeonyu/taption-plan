// CRD1128A01 2-3: PostHog 사용량 동기화(읽기 전용 `billing:read` 개인 키).
export const posthogProvider = {
  id: "posthog",
  label: "PostHog",
  async sync({ creds, grants, day, now, fetcher }) {
    const apiKey = creds("POSTHOG_BILLING_API_KEY");
    if (!apiKey) return { status: "skipped", items: [], message: "POSTHOG_BILLING_API_KEY 미설정" };
    const matched = (grants ?? []).filter((g) => g.service === "posthog");
    if (!matched.length) return { status: "skipped", items: [], message: "등록된 PostHog 크레딧 행 없음" };

    const host = (creds("POSTHOG_HOST") || "https://us.posthog.com").replace(/\/+$/, "");
    const res = await fetcher(`${host}/api/billing/`, {
      method: "GET", headers: { authorization: `Bearer ${apiKey}`, accept: "application/json" },
    });
    if (res.status === 401 || res.status === 403) return { status: "error", items: [], message: `PostHog 인증·권한 실패(${res.status}) — billing:read 범위를 확인하세요` };
    if (!res.ok) return { status: "error", items: [], message: `PostHog 응답 오류(${res.status})` };
    let data;
    try { data = await res.json(); } catch { return { status: "error", items: [], message: "PostHog 응답 해석 실패" }; }

    const products = Array.isArray(data?.products) ? data.products : [];
    const analytics = products.find((p) => p?.type === "product_analytics") ?? products[0] ?? null;
    const eventsUsed = Number(analytics?.current_usage);
    const usdUsed = Number(data?.current_total_amount_usd ?? analytics?.current_amount_usd);
    const items = [];
    for (const g of matched) {
      if (g.unit === "events" && Number.isFinite(eventsUsed) && eventsUsed >= 0) {
        items.push({ grantId: g.id, metric: "used", day, source: "provider", value: eventsUsed, unit: "events", observedAt: now });
      } else if (g.unit === "usd" && Number.isFinite(usdUsed) && usdUsed >= 0) {
        items.push({ grantId: g.id, metric: "used", day, source: "provider", value: Number(usdUsed.toFixed(4)), unit: "usd", observedAt: now });
      }
    }
    return { status: "ok", items, message: items.length ? `PostHog ${items.length}건 동기화` : "PostHog 사용량 숫자 없음" };
  },
};
