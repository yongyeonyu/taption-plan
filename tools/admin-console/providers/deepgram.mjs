// CRD1128A01 2-3: Deepgram 프로젝트 잔액 동기화(`GET /v1/projects/{project_id}/balances`).
// 프로젝트 ID·키는 응답·로그에 남기지 않는다.
export const deepgramProvider = {
  id: "deepgram",
  label: "Deepgram",
  async sync({ creds, grants, day, now, fetcher }) {
    const apiKey = creds("DEEPGRAM_API_KEY");
    const projectId = creds("DEEPGRAM_PROJECT_ID");
    if (!apiKey || !projectId) return { status: "skipped", items: [], message: "DEEPGRAM_API_KEY / DEEPGRAM_PROJECT_ID 미설정" };
    const matched = (grants ?? []).filter((g) => g.service === "deepgram" && g.unit === "usd");
    if (!matched.length) return { status: "skipped", items: [], message: "등록된 Deepgram USD 크레딧 행 없음" };

    const res = await fetcher(`https://api.deepgram.com/v1/projects/${encodeURIComponent(projectId)}/balances`, {
      method: "GET", headers: { authorization: `Token ${apiKey}`, accept: "application/json" },
    });
    if (res.status === 401 || res.status === 403) return { status: "error", items: [], message: `Deepgram 인증 실패(${res.status})` };
    if (!res.ok) return { status: "error", items: [], message: `Deepgram 응답 오류(${res.status})` };
    let data;
    try { data = await res.json(); } catch { return { status: "error", items: [], message: "Deepgram 응답 해석 실패" }; }
    const balances = Array.isArray(data?.balances) ? data.balances : [];
    const total = balances.reduce((acc, b) => acc + (Number.isFinite(Number(b?.amount)) ? Number(b.amount) : 0), 0);
    if (!balances.length) return { status: "ok", items: [], message: "Deepgram 잔액 항목 없음" };
    const items = matched.map((g) => ({
      grantId: g.id, metric: "remaining", day, source: "provider",
      value: Number(Math.max(0, total).toFixed(4)), unit: "usd", observedAt: now,
    }));
    return { status: "ok", items, message: `Deepgram 잔액 ${items.length}건 동기화` };
  },
};
