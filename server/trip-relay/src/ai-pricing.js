// QTA1124A01: 서버 AI 단가(1K 토큰당 USD). 대표님 콘솔 실측 2026-11-24. 모델·단가가 바뀌면 이 파일만 고친다.
// 지출은 마이크로달러(µ$) 정수로 센다: 호출 1회(입력 9,500 + 출력 500 토큰) = 690 µ$, $50 = 50,000,000 µ$.
// 모르는 모델은 추측하지 않는다(api-limits.js와 같은 원칙): estimateMicros가 null을 돌려주면 「확인 불가」로만 센다.
export const AI_PRICING = Object.freeze({
  "us.amazon.nova-lite-v1:0": Object.freeze({ inputPer1k: 0.00006, outputPer1k: 0.00024 }),
});

export const MICROS_PER_USD = 1_000_000;

/** 이 모델·토큰 수의 추정 지출(µ$, 정수). 단가표에 없는 모델이면 null(0으로 채우지 않는다). */
export function estimateMicros(model, usage) {
  const price = typeof model === "string" ? AI_PRICING[model] : undefined;
  if (!price) return null;
  const tokens = (value) => (Number.isFinite(value) && value > 0 ? value : 0);
  const usd = (tokens(usage?.inputTokens) / 1000) * price.inputPer1k + (tokens(usage?.outputTokens) / 1000) * price.outputPer1k;
  return Math.round(usd * MICROS_PER_USD);
}

/** 여러 왕복의 지출 합. 한 왕복이라도 모르는 모델이면 unknown = 1(호출 1회를 「확인 불가」로 센다)이고 아는 몫만 더한다. */
export function spendOf(rounds) {
  let micros = 0, unknown = 0;
  for (const round of rounds) {
    const value = estimateMicros(round.model, round.usage);
    if (value === null) unknown = 1; else micros += value;
  }
  return { micros, unknown };
}
