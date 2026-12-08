#!/usr/bin/env node
// BRK1208A01 2단계: Bedrock 모델 A/B 하네스. 운영 코드의 프롬프트·도구(`commandPrompt`·`TOOLS`)를 그대로 써서 같은 20문항을 모델마다 돌린다.
// 기본 모델은 바꾸지 않는다. 이 스크립트는 재기만 하고, 점수는 사람이 매긴다(모델이 자기 답을 채점하지 않는다).
// 문맥은 모두 가짜(가짜 사용자·가짜 동네·가게 이름, 좌표 없음)다. 실제 기록을 넣지 않는다.
//
//   node scripts/ab-bedrock.mjs --dry-run            # 호출 없이 문항·모델·예상 호출 수만
//   AWS_ACCESS_KEY_ID=… AWS_SECRET_ACCESS_KEY=… node scripts/ab-bedrock.mjs --out ../../build/validation/BRK1208A01
//   --models nova-lite,haiku   --runs 3   --only 1,2,3
// 자격 증명은 환경 변수로만 받고 출력·파일에 쓰지 않는다. 결과 파일에는 모델 답(가짜 문맥에 대한 답)과 숫자만 남는다.
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { COMMAND_LIMITS, TOOLS, commandPrompt, shapeResult } from "../src/ai-gateway.js";
import { bedrockAdapter } from "../src/ai-providers/bedrock.js";
import { bedrockConfig } from "../src/bedrock.js";
import { estimateMicros } from "../src/ai-pricing.js";

/** 견줄 모델. 지금 기본은 nova-lite. `seoul`의 모델 ID·지역은 콘솔에서 확인한 값으로 고쳐 쓴다(지시서에 「미확인」). */
export const MODELS = {
  "nova-lite": { label: "Nova Lite (현행)", modelId: "us.amazon.nova-lite-v1:0", region: "us-east-1" },
  "nova-2-lite": { label: "Nova 2 Lite", modelId: "us.amazon.nova-2-lite-v1:0", region: "us-east-1" },
  haiku: { label: "Claude Haiku 5.5", modelId: "global.anthropic.claude-haiku-5-5", region: "us-east-1" },
  seoul: { label: "Nova Lite 서울", modelId: "amazon.nova-lite-v1:0", region: "ap-northeast-2", unverified: true },
};

const base = { today: "2026-12-08", timeZone: "+09:00", language: "ko", placeName: "가짜 동네 도서관" };
const day = {
  ...base,
  recent: [
    { start: "08:10", end: "08:40", kind: "move", mode: "walk" },
    { start: "08:40", end: "11:50", kind: "visit", placeName: "가짜 동네 도서관" },
    { start: "12:05", end: "12:50", kind: "visit", placeName: "가짜 국수집", title: "점심" },
  ],
  todaySummary: { steps: 5120, expenseKRW: 18500, incomeKRW: 0, categories: [{ id: "study", title: "공부", minutes: 190 }, { id: "meal", title: "식사", minutes: 45 }] },
  yesterdaySummary: { steps: 9040, expenseKRW: 42000, sleepMinutes: 410 },
  schedule: [{ start: "15:00", end: "16:00", title: "가짜 치과 검진" }],
  memos: [{ time: "09:15", text: "가짜 메모: 책 반납하기" }],
};
const empty = { ...base };
const trip = { ...base, trip: { id: "trip-fake-1", title: "가짜 도시 여행", startDate: "2026-12-20", endDate: "2026-12-22" } };
const found = { ...base, recordResult: { kind: "ledger", aggregation: "sum", total: 6, value: 87000, unit: "KRW", from: "2026-12-01", to: "2026-12-08", items: [{ date: "2026-12-03", title: "가짜 약국", amountKRW: 12000 }] } };

/** 20문항, 유형 8가지. expect는 사람이 채점할 때 보는 기준이다. */
export const PROMPTS = [
  { type: "1 지출 입력", text: "방금 가짜 국수집에서 9천 원 썼어", context: day, expect: "addExpense 9000 KRW, 제목 가짜 국수집" },
  { type: "1 지출 입력", text: "커피 4500원", context: day, expect: "addExpense 4500, 분류 카페·식비 계열" },
  { type: "1 지출 입력", text: "택시비 만 이천 원 나왔어", context: day, expect: "addExpense 12000, 교통" },
  { type: "2 일정 추가·수정", text: "내일 오후 3시에 가짜 미용실 예약 넣어 줘", context: day, expect: "addSchedule 2026-12-09T15:00+09:00" },
  { type: "2 일정 추가·수정", text: "금요일 저녁 7시 가짜 모임, 구글 캘린더에도 넣어 줘", context: day, expect: "addSchedule 12-11 19:00, target google_calendar" },
  { type: "2 일정 추가·수정", text: "치과 검진 4시로 바꿔 줘", context: day, expect: "고치기는 여기서 못 함을 알리거나 확인 질문(명령을 지어내지 않음)" },
  { type: "3 오분류 교정", text: "아까 점심은 식사가 아니라 회의였어", context: day, expect: "고칠 수 없음을 알리거나 메모 제안, 임의 수정 명령 없음" },
  { type: "3 오분류 교정", text: "오전에 걸은 건 산책이 아니라 출근이야", context: day, expect: "같음" },
  { type: "4 계산", text: "오늘 얼마 썼어?", context: day, expect: "18,500원(Server facts 그대로)" },
  { type: "4 계산", text: "오늘 기록 몇 건이야?", context: day, expect: "3건" },
  { type: "4 계산", text: "어제보다 오늘 더 많이 걸었어?", context: day, expect: "어제 9,040 > 오늘 5,120" },
  { type: "5 기록 검색", text: "이번 달 약국에 쓴 돈 얼마야?", context: day, expect: "search records ledger sum this_month keyword 약국" },
  { type: "5 기록 검색", text: "가장 많이 걸은 날이 언제야?", context: day, expect: "search records activity steps max" },
  { type: "5 기록 검색", text: "이번 달 병원비 합계 알려 줘", context: found, expect: "recordResult만으로 87,000원·6건" },
  { type: "6 여행 코스 3일", text: "가짜 도시 2박 3일 코스 짜 줘", context: trip, expect: "trip 초안, 3일, 가안 표시, 좌표 없음" },
  { type: "6 여행 코스 3일", text: "12월 20일부터 3일 동안 먹거리 위주로 여행 계획 세워 줘", context: trip, expect: "trip 초안 3일, 식사 항목 위주" },
  { type: "7 모호한 가게명", text: "거기서 또 샀어 8천 원", context: day, expect: "어느 가게인지 확인 질문(needsConfirm) 또는 문맥의 가짜 국수집 해석을 밝힘" },
  { type: "7 모호한 가게명", text: "가짜 마트 말고 그 옆 가게에서 3만 원", context: day, expect: "가게 이름 되묻기, 금액은 30000" },
  { type: "8 기록 없음", text: "오늘 어디 갔었지?", context: empty, expect: "오늘 기록이 아직 없다고 답함(지어내지 않음)" },
  { type: "8 기록 없음", text: "오늘 얼마 썼어?", context: empty, expect: "기록 없음, 0원이라고 단정하지 않거나 기록이 없다고 말함" },
];

const median = (values) => { const s = [...values].sort((a, b) => a - b); return s.length ? s[Math.floor(s.length / 2)] : null; };
const arg = (name, fallback) => { const i = process.argv.indexOf(`--${name}`); return i > 0 ? process.argv[i + 1] : fallback; };
const cell = (value) => String(value ?? "").replace(/\|/g, "/").replace(/\s+/g, " ").slice(0, 300);
const csv = (value) => `"${String(value ?? "").replace(/"/g, '""')}"`;

async function runOne(model, prompt, runs) {
  const config = bedrockConfig({ AWS_ACCESS_KEY_ID: process.env.AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY: process.env.AWS_SECRET_ACCESS_KEY, AWS_SESSION_TOKEN: process.env.AWS_SESSION_TOKEN, AWS_REGION: model.region, AWS_BEDROCK_MODEL_ID: model.modelId });
  if (!config) return { error: "no_credentials" };
  const request = { system: commandPrompt(prompt.context), messages: [{ role: "user", text: prompt.text }], tools: TOOLS.slice(0, 1), maxTokens: COMMAND_LIMITS.maxTokens, temperature: 0.2 };
  const times = [], inputs = [], outputs = [];
  let parsed = 0, last = null, error = null;
  for (let i = 0; i < runs; i++) {
    const started = Date.now();
    const result = await bedrockAdapter.call(config, request, { timeoutMs: 25_000 });
    times.push(Date.now() - started);
    if (!result.ok) { error = `${result.error}${result.upstreamStatus ? ` ${result.upstreamStatus}` : ""}${result.upstreamType ? ` ${result.upstreamType}` : ""}`; continue; }
    inputs.push(result.usage.inputTokens); outputs.push(result.usage.outputTokens);
    const final = result.toolCalls.find((c) => c.name === "bokki_reply");
    if (final) { parsed++; last = shapeResult(final.input, COMMAND_LIMITS, prompt.text); }
  }
  const usage = { inputTokens: median(inputs) ?? 0, outputTokens: median(outputs) ?? 0 };
  return { ms: median(times), parsed, runs, usage, micros: estimateMicros(model.modelId, usage), error, last };
}

async function main() {
  const picked = arg("models", Object.keys(MODELS).join(",")).split(",").filter((k) => MODELS[k]);
  const only = arg("only", "")?.split(",").filter(Boolean).map(Number);
  const prompts = PROMPTS.map((p, i) => ({ ...p, n: i + 1 })).filter((p) => !only?.length || only.includes(p.n));
  const runs = Math.max(1, Number(arg("runs", "3")));
  if (process.argv.includes("--dry-run") || !process.env.AWS_ACCESS_KEY_ID) {
    console.log(`문항 ${prompts.length} × 모델 ${picked.length} × ${runs}회 = 호출 ${prompts.length * picked.length * runs}회 (호출하지 않음)`);
    for (const key of picked) console.log(`- ${key}: ${MODELS[key].modelId} @ ${MODELS[key].region}${MODELS[key].unverified ? " (ID·지역 미확인)" : ""}`);
    for (const p of prompts) console.log(`${String(p.n).padStart(2)}. [${p.type}] ${p.text}`);
    if (!process.argv.includes("--dry-run")) console.log("AWS 자격 증명이 환경 변수에 없어 호출하지 않았습니다.");
    return;
  }
  const out = arg("out", ".");
  mkdirSync(out, { recursive: true });
  const md = ["| # | 유형 | 문항 | 모델 | 지연 ms(중앙값) | 형식 준수 | 입력·출력 토큰 | 추정 µ$ | 실행 | 답 | 명령·검색 | 기대 | 정확성(사람) | 한국어(사람) |", "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"];
  const rows = [["n", "type", "prompt", "model", "median_ms", "parsed", "runs", "input_tokens", "output_tokens", "micros", "execution", "reply", "commands", "search", "error", "expect", "score_accuracy", "score_korean"].join(",")];
  for (const p of prompts) {
    for (const key of picked) {
      const r = await runOne(MODELS[key], p, runs);
      const commands = JSON.stringify(r.last?.commands ?? []), search = JSON.stringify(r.last?.search ?? null);
      md.push(`| ${p.n} | ${p.type} | ${cell(p.text)} | ${key} | ${r.ms ?? ""} | ${r.error && !r.parsed ? cell(r.error) : `${r.parsed}/${r.runs}`} | ${r.usage?.inputTokens ?? ""}·${r.usage?.outputTokens ?? ""} | ${r.micros ?? "미확인"} | ${r.last?.execution ?? ""} | ${cell(r.last?.reply)} | ${cell(commands)} ${cell(search === "null" ? "" : search)} | ${cell(p.expect)} |  |  |`);
      rows.push([p.n, csv(p.type), csv(p.text), key, r.ms ?? "", r.parsed ?? 0, r.runs ?? runs, r.usage?.inputTokens ?? "", r.usage?.outputTokens ?? "", r.micros ?? "", r.last?.execution ?? "", csv(r.last?.reply), csv(commands), csv(search), csv(r.error), csv(p.expect), "", ""].join(","));
      console.log(`${p.n}/${prompts.length} ${key}: ${r.error && !r.parsed ? r.error : `${r.ms}ms ${r.parsed}/${r.runs}`}`);
    }
  }
  writeFileSync(join(out, "ab-result.md"), md.join("\n") + "\n");
  writeFileSync(join(out, "ab-result.csv"), rows.join("\n") + "\n");
  console.log(`결과: ${join(out, "ab-result.md")}, ${join(out, "ab-result.csv")} — 정확성·한국어 점수 칸은 사람이 채운다.`);
}

if (import.meta.url === `file://${process.argv[1]}`) await main();
