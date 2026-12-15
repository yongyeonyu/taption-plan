// CRD1128A01 2-3: Algolia Usage API 동기화. Grow 등 Usage API 미지원 요금제(403)는 오류로 멈추지 않고 안내한다.
export const algoliaProvider = {
  id: "algolia",
  label: "Algolia",
  async sync({ creds, grants, day, now, fetcher }) {
    const appId = creds("ALGOLIA_APP_ID");
    const apiKey = creds("ALGOLIA_USAGE_API_KEY");
    if (!appId || !apiKey) return { status: "skipped", items: [], message: "ALGOLIA_APP_ID / ALGOLIA_USAGE_API_KEY 미설정" };
    const matched = (grants ?? []).filter((g) => g.service === "algolia" && g.unit === "requests");
    if (!matched.length) return { status: "skipped", items: [], message: "등록된 Algolia 요청 수 행 없음" };

    const start = `${day.slice(0, 7)}-01T00:00:00Z`;
    const end = new Date(now).toISOString();
    const url = `https://usage.algolia.com/1/usage/total_search_requests?startDate=${encodeURIComponent(start)}&endDate=${encodeURIComponent(end)}`;
    const res = await fetcher(url, {
      method: "GET",
      headers: { "x-algolia-application-id": appId, "x-algolia-api-key": apiKey, accept: "application/json" },
    });
    if (res.status === 403) return { status: "unsupported", items: [], message: "Algolia Usage API 미지원 요금제(403) — 대시보드에서 확인 후 수동 입력" };
    if (res.status === 401) return { status: "error", items: [], message: "Algolia 인증 실패(401)" };
    if (!res.ok) return { status: "error", items: [], message: `Algolia 응답 오류(${res.status})` };
    let data;
    try { data = await res.json(); } catch { return { status: "error", items: [], message: "Algolia 응답 해석 실패" }; }
    const series = Array.isArray(data?.total_search_requests) ? data.total_search_requests : [];
    const total = series.reduce((acc, row) => acc + (Number.isFinite(Number(row?.v)) ? Number(row.v) : 0), 0);
    const items = matched.map((g) => ({ grantId: g.id, metric: "used", day, source: "provider", value: total, unit: "requests", observedAt: now }));
    return { status: "ok", items, message: `Algolia ${items.length}건 동기화` };
  },
};
