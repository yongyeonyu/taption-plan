// CRD1128A01 2-3: ElevenLabs 구독 문자 사용량 동기화(`GET /v1/user/subscription`). 숫자만 기록한다.
export const elevenlabsProvider = {
  id: "elevenlabs",
  label: "ElevenLabs",
  async sync({ creds, grants, day, now, fetcher }) {
    const apiKey = creds("ELEVENLABS_API_KEY");
    if (!apiKey) return { status: "skipped", items: [], message: "ELEVENLABS_API_KEY 미설정" };
    const matched = (grants ?? []).filter((g) => g.service === "elevenlabs");
    if (!matched.length) return { status: "skipped", items: [], message: "등록된 ElevenLabs 크레딧 행 없음" };

    const res = await fetcher("https://api.elevenlabs.io/v1/user/subscription", {
      method: "GET", headers: { "xi-api-key": apiKey, accept: "application/json" },
    });
    if (res.status === 401 || res.status === 403) return { status: "error", items: [], message: `ElevenLabs 인증 실패(${res.status})` };
    if (!res.ok) return { status: "error", items: [], message: `ElevenLabs 응답 오류(${res.status})` };
    let data;
    try { data = await res.json(); } catch { return { status: "error", items: [], message: "ElevenLabs 응답 해석 실패" }; }
    const used = Number(data?.character_count);
    const limit = Number(data?.character_limit);
    if (!Number.isFinite(used) || used < 0) return { status: "error", items: [], message: "ElevenLabs 문자 사용량 없음" };

    const items = [];
    for (const g of matched) {
      if (g.unit === "chars") {
        items.push({ grantId: g.id, metric: "used", day, source: "provider", value: used, unit: "chars", observedAt: now });
        if (Number.isFinite(limit) && limit >= 0) {
          items.push({ grantId: g.id, metric: "remaining", day, source: "provider", value: Math.max(0, limit - used), unit: "chars", observedAt: now });
        }
      }
    }
    return { status: "ok", items, message: `ElevenLabs ${items.length}건 동기화` };
  },
};
