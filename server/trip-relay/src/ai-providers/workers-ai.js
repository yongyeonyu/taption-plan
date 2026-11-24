// QTA1124A01 12절: Cloudflare Workers AI 자리만 둔다. 실제 전환은 대표 결정이라 지금은 꺼져 있다(configured가 항상 null).
// 켤 때 할 일: 바인딩(env.AI)·모델 ID·도구 호출 모양 맞추기·단가 실측(ai-pricing.js) — 이 파일과 단가표만 고친다.
export const workersAiAdapter = Object.freeze({
  id: "workers-ai",
  label: "Cloudflare Workers AI (꺼짐)",
  configured: () => null,
  model: () => "workers-ai",
  call: async () => ({ ok: false, status: 503, error: "ai_unavailable" }),
});
