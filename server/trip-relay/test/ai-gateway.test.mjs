// AIG1122A01 Step 2: /ai/command — 문맥(장소 이름만)·쿼터 차감·중복 요청·Bedrock→Azure 폴백·장소 도구 순서·확신도 실행 단계·여행 가안. 키·장소·사람은 모두 가짜다.
import assert from "node:assert/strict";
import test from "node:test";
import { checkConfigPatch, newId, writeConfig } from "../src/ai-core.js";
import { COMMAND_LIMITS, readCommand, readWeather, searchPlaces, shapeResult, shapeSearch } from "../src/ai-gateway.js";
import { handle } from "../src/index.js";
import { FakeD1 } from "./fake-d1.mjs";
import { makeEnv } from "./fakes.mjs";

const ORIGIN = "https://relay.example.com";
const BEDROCK = { AWS_ACCESS_KEY_ID: "TESTKEYID0000000", AWS_SECRET_ACCESS_KEY: "test-secret-not-a-real-key", AWS_REGION: "ap-northeast-2" };
const AZURE = { AZURE_OPENAI_ENDPOINT: "https://fake-bokki.openai.azure.com", AZURE_OPENAI_API_KEY: "fake-azure-key", AZURE_OPENAI_DEPLOYMENT: "gpt-fake" };
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");

const bedrockTool = (name, input, id = "t1") => ({ output: { message: { role: "assistant", content: [{ toolUse: { toolUseId: id, name, input } }] } }, stopReason: "tool_use", usage: { inputTokens: 100, outputTokens: 30 } });
const reply = (input) => bedrockTool("bokki_reply", { intent: "record", confidence: 0.95, ...input });

/** 상류 가짜: 주소로 공급자를 가르고, 정한 답을 차례로 준다. */
function upstream(script) {
  const calls = [];
  const queue = { bedrock: [...(script.bedrock ?? [])], azure: [...(script.azure ?? [])] };
  const fetcher = async (url, init = {}) => {
    const href = String(url);
    const kind = href.includes("bedrock-runtime") ? "bedrock" : href.includes("openai.azure.com") ? "azure" : href.includes("algolia.net") ? "algolia"
      : href.includes("apis.data.go.kr") ? "tour" : href.includes("dapi.kakao.com") ? "kakao" : "other";
    calls.push({ kind, url: href, body: init.body ? JSON.parse(init.body) : null });
    if (kind === "bedrock" || kind === "azure") {
      const next = queue[kind].shift();
      if (next === undefined || typeof next === "number") return new Response("{}", { status: next ?? 500, headers: next === 424 ? { "x-amzn-errortype": "ModelErrorException:http://internal.amazon.com/" } : {} });
      return new Response(JSON.stringify(next), { status: 200 });
    }
    const answer = script[kind];
    if (answer === undefined) return new Response("{}", { status: 500 });
    return new Response(JSON.stringify(answer), { status: 200 });
  };
  return { calls, fetcher };
}

async function owner(script = {}, env = BEDROCK) {
  const up = upstream(script);
  const made = makeEnv({ ...env, RELAY_DB: new FakeD1(), FETCH: up.fetcher, ...(script.env ?? {}) });
  const key = randomKey();
  assert.equal((await handle(new Request(`${ORIGIN}/register`, { method: "POST", headers: { authorization: `Bearer ${key}` } }), { ...made.env, POST_LIMIT: undefined })).status, 201);
  return { env: made.env, clock: made.clock, key, up };
}
const command = (text, extra = {}) => ({ format: "bokki-ai-command", version: 1, reqId: newId("req"), text, ...extra });
const ask = (o, body) => handle(new Request(`${ORIGIN}/ai/command`, { method: "POST", headers: { authorization: `Bearer ${o.key}`, "content-type": "application/json" }, body: JSON.stringify(body) }), o.env);

test("readCommand: 정한 칸만 옮기고 좌표 칸·글 속 좌표·카드번호는 지운다", () => {
  const parsed = readCommand(command("아까 거기 주차비 이천 원 넣어줘 37.4012, 126.7311", {
    turns: [{ role: "assistant", text: "무엇을 도와드릴까요?" }, { role: "user", text: "카드 4111 1111 1111 1111" }],
    context: {
      today: "2026-11-22", timeZone: "+09:00", tz: "Asia/Seoul", language: "ko", placeName: "동아웰빙타운", latitude: 37.4, lng: 126.7, location: { lat: 1, lng: 2 },
      recent: [{ start: "13:05", end: "13:20", kind: "move", mode: "automotive", placeName: "동아웰빙타운 주차장", lat: 37.4 }, { start: "bad", kind: "x" }],
      schedule: [{ start: "2026-11-22T15:00:00+09:00", title: "치과" }], memos: [{ time: "12:00", text: "주차 편함" }],
    },
  }));
  assert.equal(parsed.error, undefined);
  assert.equal(parsed.text.includes("37.4012"), false);
  assert.deepEqual(parsed.redacted, ["cardNumber", "coordinates"]);
  assert.equal(parsed.tz, "Asia/Seoul");
  assert.deepEqual(parsed.context.recent, [{ start: "13:05", kind: "move", end: "13:20", mode: "automotive", placeName: "동아웰빙타운 주차장" }]);
  const flat = JSON.stringify(parsed);
  for (const bad of ["latitude", "\"lat\"", "\"lng\"", "location", "126.7"]) assert.equal(flat.includes(bad), false, bad);
  for (const [body, error] of [[{ ...command("x"), format: "x" }, "bad_format"], [{ ...command("x"), reqId: "req_short" }, "bad_req_id"], [command(" "), "bad_text"], [command("가".repeat(1001)), "text_too_long"]]) {
    assert.equal(readCommand(body).error, error);
  }
});

test("확신도 3단계: 확신이 높은 하나는 auto, 모호하거나 여러 개·가안은 confirm, 바꿀 것이 없으면 none", () => {
  const memo = { action: "addMemo", text: "주차 편했고 화장실 깔끔함" };
  assert.equal(shapeResult({ reply: "적어 둘게요", intent: "record", confidence: 0.92, commands: [memo] }).execution, "auto");
  const low = shapeResult({ reply: "등록할까요?", intent: "record", confidence: 0.6, commands: [{ action: "addExpense", amount: 2000, title: "동아웰빙타운 주차장" }], confirmText: "동아웰빙타운 주차장 2,000원 등록할까요?" });
  assert.deepEqual([low.execution, low.confirmText], ["confirm", "동아웰빙타운 주차장 2,000원 등록할까요?"]);
  assert.equal(shapeResult({ reply: "x", intent: "record", confidence: 0.99, needsConfirm: true, commands: [memo] }).execution, "confirm");
  assert.equal(shapeResult({ reply: "x", intent: "record", confidence: 0.99, commands: [memo, memo] }).execution, "confirm");
  assert.equal(shapeResult({ reply: "지난주 토요일엔 카페에 갔어요", intent: "question", confidence: 0.9 }).execution, "none");
  const bad = shapeResult({ reply: "x", intent: "nope", confidence: 7, commands: [{ action: "deleteMemo", id: "m1" }, { action: "addMemo" }] });
  assert.deepEqual([bad.intent, bad.confidence, bad.commands.length, bad.dropped], ["other", 1, 0, 2], "고치기·지우기와 빈 명령은 버린다");
});

test("여행 가안: 1박 2일 항공 가안 블록이 is_draft로 돌아오고 항상 확인을 받는다", () => {
  const trip = {
    title: "도쿄 쇼핑 1박 2일", startDate: "2026-12-12", endDate: "2026-12-13", items: [
      { id: "f1", type: "flight", title: "[가안] 김포 → 도쿄", start: "2026-12-12T06:30:00+09:00", place: { name: "김포공항", latitude: 37.5 } },
      { id: "s1", type: "activity", title: "시부야 쇼핑", start: "2026-12-12T13:00:00+09:00" },
      { id: "f2", type: "flight", title: "[가안] 도쿄 → 김포", start: "2026-12-13T19:00:00+09:00" },
    ],
  };
  const out = shapeResult({ reply: "가안을 만들었어요", intent: "plan_trip", confidence: 0.9, trip });
  assert.equal(out.execution, "confirm");
  assert.equal(out.draft.is_draft, true);
  assert.equal(out.draft.trip.format, "bokki-trip");
  assert.equal(out.draft.trip.items.every((item) => item.is_draft === true), true);
  assert.deepEqual(out.draft.trip.items.map((i) => i.title), ["[가안] 김포 → 도쿄", "시부야 쇼핑", "[가안] 도쿄 → 김포"]);
  assert.equal(JSON.stringify(out).includes("latitude"), false);
});

test("장소 도구 순서: Algolia → TourAPI → 카카오, 좌표는 돌려주지 않고 카카오는 서버 하루 30건", async () => {
  const algolia = { ALGOLIA_APP_ID: "TESTAPP123", ALGOLIA_SEARCH_KEY: "fake-search" };
  const hit = { hits: [{ objectID: "c:1:a", nameKo: "라멘 가게", area: "신주쿠", category: "restaurant", lat: 35.6, lng: 139.7 }] };
  const tour = { response: { body: { items: { item: [{ title: "경복궁", addr1: "서울 종로구", mapx: "126.97", mapy: "37.57" }] } } } };
  const kakao = { documents: [{ place_name: "동아웰빙타운 주차장", road_address_name: "예시로 1", category_group_name: "주차장", x: "126.7", y: "37.4" }] };
  let o = await owner({ algolia: hit, tour, kakao, env: { ...algolia, TOUR_API_KEY: "fake-tour", KAKAO_REST_API_KEY: "fake-kakao" } });
  assert.deepEqual(await searchPlaces(o.env, { query: "라멘", area: "신주쿠" }), { source: "algolia", places: [{ name: "라멘 가게", address: "신주쿠", category: "restaurant" }] });
  o = await owner({ algolia: { hits: [] }, tour, kakao, env: { ...algolia, TOUR_API_KEY: "fake-tour", KAKAO_REST_API_KEY: "fake-kakao" } });
  assert.equal((await searchPlaces(o.env, { query: "경복궁" })).source, "tourapi");
  o = await owner({ kakao, env: { KAKAO_REST_API_KEY: "fake-kakao" } });
  const found = await searchPlaces(o.env, { query: "동아웰빙타운" });
  assert.equal(found.source, "kakao");
  assert.equal(JSON.stringify(found).match(/126\.7|37\.4|"x"|"y"/), null, "좌표 없음");
  for (let i = 1; i < COMMAND_LIMITS.kakaoGlobalDaily; i++) await searchPlaces(o.env, { query: "동아웰빙타운" });
  assert.equal((await searchPlaces(o.env, { query: "동아웰빙타운" })).source, null, "하루 30건 하드 캡");
});

test("/ai/command: 성공 응답만 쿼터 1회 차감, 같은 reqId는 10분 안엔 같은 답·뒤엔 409, 맥락은 장소 이름만 상류로 간다", async () => {
  const o = await owner({ bedrock: [reply({ reply: "메모했어요", commands: [{ action: "addMemo", text: "주차 편했고 화장실 깔끔함" }] }), 500, 500] });
  const body = command("방금 동아웰빙타운 주차 편했고 화장실 깔끔함 메모", { context: { tz: "Asia/Seoul", placeName: "동아웰빙타운", latitude: 37.4012 } });
  const response = await ask(o, body);
  assert.equal(response.status, 200);
  const result = await response.json();
  assert.deepEqual([result.source, result.execution, result.commands[0].action, result.quota.daily.used, result.provider], ["built_in_ai", "auto", "addMemo", 1, "bedrock"]);
  assert.match(result.agtId, /^agt_/);
  const sent = JSON.stringify(o.up.calls.find((c) => c.kind === "bedrock").body);
  assert.equal(sent.includes("동아웰빙타운"), true);
  assert.equal(sent.includes("37.4012"), false, "좌표는 AI로 가지 않는다");
  const calls = o.up.calls.length;
  const replayed = await ask(o, body);
  assert.deepEqual(await replayed.json(), result, "10분 안에 다시 오면 같은 답");
  assert.equal(o.up.calls.length, calls, "모델을 다시 부르지 않는다");
  const kept = [...o.env.USER_STATE.instances].filter(([name]) => name.startsWith("reply:"));
  assert.equal(kept.length >= 1, true);
  const stored = JSON.stringify([...kept[0][1].storage.map]);
  assert.equal(stored.includes("sealed") && !stored.includes("메모했어요"), true, "봉인해서만 둔다");
  assert.equal(kept[0][1].storage.alarm > 0, true, "알람으로 지운다");
  const base = o.env.NOW();
  o.env.NOW = () => base + COMMAND_LIMITS.replyKeepMs + 1;
  const again = await ask(o, body);
  assert.equal(again.status, 409, "시간이 지나면 같은 reqId는 거절");
  assert.equal((await again.json()).status, "done");
  // 상류가 실패하면 차감하지 않고 on_device로 넘긴다.
  const failedBody = command("오늘 일정 알려줘");
  const failed = await ask(o, failedBody);
  assert.equal(failed.status, 502);
  assert.equal((await failed.json()).fallback, "on_device");
  // 실패한 reqId는 다시 보내면(오프라인 큐) 다시 처리한다. 버리지 않는다.
  o.up.calls.length = 0;
  const retried = await ask(o, failedBody);
  assert.notEqual(retried.status, 409, "실패한 작업은 같은 reqId로 다시 맡는다");
  assert.equal(o.up.calls.some((c) => c.kind === "bedrock"), true);
  const quota = await (await handle(new Request(`${ORIGIN}/ai/quota`, { headers: { authorization: `Bearer ${o.key}` } }), o.env)).json();
  assert.equal(quota.daily.used, 1, "실패는 세지 않는다");
});

test("/ai/command: 쿼터가 다 차면 429 quota_exceeded + fallback on_device, 상류는 부르지 않는다", async () => {
  // QTA1124A01: 무료 체험은 주 5회(예전 웰컴 하루 15회에서 바뀜).
  const o = await owner({ bedrock: Array.from({ length: 6 }, () => reply({ reply: "네" })) });
  for (let i = 0; i < 5; i++) assert.equal((await ask(o, command(`질문 ${i}`))).status, 200);
  const before = o.up.calls.length;
  const over = await ask(o, command("하나 더"));
  assert.equal(over.status, 429);
  assert.deepEqual([(await over.json()).error], ["quota_exceeded"]);
  assert.equal(o.up.calls.length, before);
});

test("/ai/command: Bedrock이 실패하면 Azure로 넘어가고, 장소 도구 결과를 넣어 한 번 더 묻는다", async () => {
  const azureSearch = { choices: [{ message: { content: null, tool_calls: [{ id: "c1", type: "function", function: { name: "search_places", arguments: JSON.stringify({ query: "동아웰빙타운" }) } }] }, finish_reason: "tool_calls" }], usage: { prompt_tokens: 50, completion_tokens: 10 } };
  const azureReply = { choices: [{ message: { content: null, tool_calls: [{ id: "c2", type: "function", function: { name: "bokki_reply", arguments: JSON.stringify({ reply: "등록할까요?", intent: "record", confidence: 0.7, needsConfirm: true, confirmText: "동아웰빙타운 주차장 2,000원 등록할까요?", commands: [{ action: "addExpense", amount: 2000, title: "동아웰빙타운 주차장", category: "transport" }] }) } }] }, finish_reason: "tool_calls" }], usage: { prompt_tokens: 80, completion_tokens: 30 } };
  const o = await owner({ bedrock: [503, 503], azure: [azureSearch, azureReply], kakao: { documents: [{ place_name: "동아웰빙타운 주차장", road_address_name: "예시로 1" }] }, env: { KAKAO_REST_API_KEY: "fake-kakao" } }, { ...BEDROCK, ...AZURE });
  await writeConfig(o.env.RELAY_DB, { azure_fallback: true }, o.clock.now);
  const response = await ask(o, command("아까 거기 주차비 이천 원 넣어줘", { context: { placeName: "동아웰빙타운" } }));
  assert.equal(response.status, 200);
  const result = await response.json();
  assert.deepEqual([result.provider, result.execution, result.confirmText, result.commands[0].amount, result.placeSources], ["azure", "confirm", "동아웰빙타운 주차장 2,000원 등록할까요?", 2000, ["kakao"]]);
  const second = o.up.calls.filter((c) => c.kind === "azure")[1].body;
  const toolMessage = second.messages.find((m) => m.role === "tool");
  assert.equal(JSON.parse(toolMessage.content).places[0].name, "동아웰빙타운 주차장");
  assert.equal(second.tools.length, 2);
});

test("/ai/command: AI 키가 하나도 없으면 503 + on_device, 주인 키가 없으면 401", async () => {
  const o = await owner({}, {});
  const none = await ask(o, command("메모해 줘"));
  assert.equal(none.status, 503);
  assert.deepEqual(await none.json(), { error: "ai_unavailable", fallback: "on_device" });
  const anon = await handle(new Request(`${ORIGIN}/ai/command`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(command("x")) }), o.env);
  assert.equal(anon.status, 401);
});

test("Nova: 도구 호출은 탐욕 디코딩으로 부르고, 424 ModelErrorException은 한 번 다시 부른다", async () => {
  const o = await owner({ bedrock: [424, reply({ reply: "회의를 넣을게요", commands: [{ action: "addMemo", text: "11시 회의" }] })] });
  const response = await ask(o, command("오늘 11시 회의"));
  assert.equal(response.status, 200);
  const sent = o.up.calls.filter((c) => c.kind === "bedrock");
  assert.equal(sent.length, 2);
  assert.equal(sent[0].body.inferenceConfig.temperature, 0);
  assert.deepEqual(sent[0].body.additionalModelRequestFields, { inferenceConfig: { topK: 1 } });
});

test("Nova: 424가 두 번이면 502 upstream, 세 번째는 부르지 않는다", async () => {
  const o = await owner({ bedrock: [424, 424, reply({ reply: "x" })] });
  const response = await ask(o, command("오늘 11시 회의"));
  assert.equal(response.status, 502);
  assert.equal((await response.json()).error, "upstream");
  assert.equal(o.up.calls.filter((c) => c.kind === "bedrock").length, 2);
});

test("도구 스키마: ACTION_GUIDE의 칸이 commands 항목 스키마에 모두 있고, trip은 칸이 적힌 객체다(Nova 제약 디코딩)", async () => {
  const { TOOLS } = await import("../src/ai-gateway.js");
  const reply = TOOLS.find((t) => t.name === "bokki_reply").schema.properties;
  const fields = Object.keys(reply.commands.items.properties);
  for (const name of ["action", "title", "start", "end", "note", "categoryId", "important", "plannedSpend", "text", "date", "time", "amount", "currency", "category", "kind", "tripId", "status", "countryCode", "regionName"]) assert.ok(fields.includes(name), name);
  assert.deepEqual(Object.keys(reply.trip.properties), ["title", "startDate", "endDate", "items"]);
  const visit = (schema, path) => {
    if (schema.type === "object") { assert.ok(schema.properties && Object.keys(schema.properties).length, `${path}: 빈 객체 스키마`); for (const [k, v] of Object.entries(schema.properties)) visit(v, `${path}.${k}`); }
    if (schema.type === "array") visit(schema.items, `${path}[]`);
  };
  for (const tool of TOOLS) visit(tool.schema, tool.name);
});

test("날씨 맥락: 정한 칸만 받고 좌표·모양이 틀린 값은 버린다", () => {
  const weather = readWeather({
    tempC: 3.04, feelsLikeC: -1, condition: "비", minC: 2, maxC: 13, precipChance: 0.93, lat: 37.4, lng: 126.7, point: { lat: 1, lng: 2 },
    hourlySummary: [{ time: "09:00", tempC: 3, condition: "비", precipChance: 0.9, lat: 1 }, { time: "bad", tempC: 4 }, { time: "12:00", tempC: 999 }, { time: "15:00", tempC: 12 }],
  });
  assert.deepEqual(weather, {
    tempC: 3, feelsLikeC: -1, condition: "비", minC: 2, maxC: 13, precipChance: 0.93,
    hourlySummary: [{ time: "09:00", tempC: 3, condition: "비", precipChance: 0.9 }, { time: "15:00", tempC: 12 }],
  });
  assert.equal(readWeather("맑음"), undefined);
  assert.equal(readWeather({ hourlySummary: [] }), undefined);
  const parsed = readCommand(command("오늘 우산 필요해?", { context: { tz: "Asia/Seoul", weather: { tempC: 3, condition: "비", precipChance: 0.93 } } }));
  assert.deepEqual(parsed.context.weather, { tempC: 3, condition: "비", precipChance: 0.93 });
});

test("/ai/command: 날씨 맥락이 시스템 프롬프트로 가고, 다른 날씨 앱을 권하지 말라고 지시한다", async () => {
  const o = await owner({ bedrock: [reply({ reply: "지금 3도, 비 올 확률 93%예요. 우산 챙기세요.", intent: "question", confidence: 0.9 })] });
  const response = await ask(o, command("오늘 우산 필요해?", { context: { tz: "Asia/Seoul", weather: { tempC: 3, condition: "비", precipChance: 0.93, minC: 2, maxC: 13 } } }));
  assert.equal(response.status, 200);
  const result = await response.json();
  assert.equal(result.execution, "none");
  const system = o.up.calls.find((c) => c.kind === "bedrock").body.system[0].text;
  assert.match(system, /"weather":\{"tempC":3,"condition":"비","minC":2,"maxC":13,"precipChance":0.93\}/);
  assert.match(system, /Never tell the user to check another weather app/);
});

test("search 칸 다듬기: 범위·도시 슬러그·분류만", () => {
  assert.deepEqual(shapeSearch({ scope: "trip_pack", query: " 라멘 ", city: "Tokyo", category: "food" }), { scope: "trip_pack", query: "라멘", city: "tokyo", category: "food" });
  assert.deepEqual(shapeSearch({ scope: "records", query: "병원", city: "서울 시내" }), { scope: "records", query: "병원" });
  assert.equal(shapeSearch({ scope: "web", query: "x" }), undefined);
  assert.equal(shapeSearch({ scope: "places", query: "  " }), undefined);
});

test("/ai/command: search records는 결과 없이 돌려주고(앱이 기기 안에서 찾음), 상류에 장소 검색을 하지 않는다", async () => {
  const o = await owner({ bedrock: [reply({ reply: "내 기록에서 찾아볼게요.", intent: "search", confidence: 0.9, search: { scope: "records", query: "병원" } })], env: { KAKAO_REST_API_KEY: "fake-kakao" } });
  const result = await (await ask(o, command("지난주 병원 기록 찾아줘"))).json();
  assert.deepEqual(result.search, { scope: "records", query: "병원" });
  assert.equal(o.up.calls.some((c) => c.kind === "kakao"), false);
});

test("/ai/command: search places는 장소 결과(장소 좌표 포함)를 붙이고, Algolia 키가 없으면 알린다. AI 도구 결과에는 좌표가 없다", async () => {
  const kakao = { documents: [{ place_name: "멘야 예시", road_address_name: "예시로 2", category_group_name: "음식점", x: "139.7", y: "35.69" }] };
  const o = await owner({ bedrock: [bedrockTool("search_places", { query: "라멘" }), reply({ reply: "찾아봤어요.", intent: "search", confidence: 0.9, search: { scope: "places", query: "라멘" } })], kakao, env: { KAKAO_REST_API_KEY: "fake-kakao" } });
  const result = await (await ask(o, command("근처 라멘집 찾아줘", { context: { latitude: 37.4, lng: 126.7 } }))).json();
  assert.deepEqual(result.search, {
    scope: "places", query: "라멘", source: "kakao", notice: "algolia_not_configured",
    results: [{ name: "멘야 예시", address: "예시로 2", category: "음식점", lat: 35.69, lng: 139.7 }],
  });
  const second = o.up.calls.filter((c) => c.kind === "bedrock")[1].body;
  assert.equal(JSON.stringify(second).includes("35.69"), false, "AI에게는 장소 좌표도 넘기지 않는다");
  assert.equal(JSON.stringify(o.up.calls.filter((c) => c.kind === "bedrock").map((c) => c.body)).includes("37.4"), false, "사용자 좌표는 상류로 가지 않는다");
});

test("/ai/command: search trip_pack은 Algolia에 도시·분류 필터를 걸어 찾는다", async () => {
  const algolia = { hits: [{ name: "Ichiran", nameKo: "이치란", area: "Shibuya", category: "food", lat: 35.66, lng: 139.7 }] };
  const o = await owner({ bedrock: [reply({ reply: "도쿄 라멘집이에요.", intent: "search", confidence: 0.9, search: { scope: "trip_pack", query: "라멘", city: "tokyo", category: "food" } })], algolia, env: { ALGOLIA_APP_ID: "TESTAPP123", ALGOLIA_SEARCH_KEY: "search-only-key" } });
  const result = await (await ask(o, command("도쿄 라멘집 찾아줘"))).json();
  assert.deepEqual(result.search, { scope: "trip_pack", query: "라멘", city: "tokyo", category: "food", source: "algolia", results: [{ name: "이치란", address: "Shibuya", category: "food", lat: 35.66, lng: 139.7 }] });
  const sent = o.up.calls.find((c) => c.kind === "algolia").body;
  assert.equal(sent.filters, "city:tokyo AND category:food");
  assert.equal(JSON.stringify(o.up.calls).includes("ALGOLIA_WRITE"), false);
});

test("/ai/command: 명령 없이 메모를 남길지 물으면 사용자 말로 메모 명령을 붙여 확인하게 한다", async () => {
  const o = await owner({ bedrock: [reply({ reply: "오늘 피곤하다는 메모를 남길까요?", intent: "other", confidence: 0.9 })] });
  const result = await (await ask(o, command("오늘 피곤하다"))).json();
  assert.deepEqual([result.execution, result.confirmText, result.commands.length, result.commands[0].action, result.commands[0].text],
    ["confirm", "오늘 피곤하다는 메모를 남길까요?", 1, "addMemo", "오늘 피곤하다"]);
});

test("shapeResult: 메모를 묻지 않는 답·검색·사용자 말이 없는 경우에는 명령을 붙이지 않는다", () => {
  for (const input of [{ reply: "오늘은 푹 쉬세요.", confidence: 0.9 }, { reply: "메모 3건이 있어요.", confidence: 0.9 },
    { reply: "메모를 남길까요?", confidence: 0.9, search: { scope: "records", query: "메모" } }]) {
    assert.equal(shapeResult(input, COMMAND_LIMITS, "피곤").commands.length, 0, input.reply);
  }
  assert.equal(shapeResult({ reply: "메모로 남겨 둘까요?", confidence: 0.9 }, COMMAND_LIMITS, "").execution, "none");
  assert.equal(shapeResult({ reply: "Want me to save it as a memo?", confidence: 0.9 }, COMMAND_LIMITS, "tired").commands[0].text, "tired");
});

test("/ai/command: 시간 안에 모델이 답하지 않으면 504로 끝내고 락을 풀어 다음 말을 받는다", async () => {
  const o = await owner({}, { ...BEDROCK, AI_COMMAND_DEADLINE_MS: "1700" });
  const answer = o.env.FETCH;
  let hang = true;
  o.env.FETCH = (url, init) => (hang
    ? new Promise((resolve, reject) => init.signal.addEventListener("abort", () => reject(new Error("aborted"))))
    : Promise.resolve(new Response(JSON.stringify(reply({ reply: "네" })), { status: 200 })));
  const keep = setInterval(() => {}, 100); // AbortSignal.timeout만으로는 프로세스가 살아 있지 않다
  try {
    const late = await ask(o, command("오늘 피곤하다"));
    assert.equal(late.status, 504);
    assert.deepEqual(await late.json(), { error: "ai_timeout", fallback: "on_device" });
    hang = false;
    assert.equal((await ask(o, command("피곤"))).status, 200);
  } finally { clearInterval(keep); o.env.FETCH = answer; }
});

test("shapeResult: 다른 곳에 저장할지 묻거나 짧은 대답이면 메모 명령을 붙이지 않는다", () => {
  for (const [text, said] of [["메모가 없어요. 지출로 저장할까요?", "커피 얼마였지"], ["메모를 지우는 건 못 해요. 대신 일정으로 저장할까요?", "메모 지워 줘"],
    ["메모를 남길까요, 일정으로 넣을까요?", "회의 있어"], ["Should I save it as an expense instead of a memo?", "coffee"], ["메모로 남길까요?", "응"]]) {
    assert.equal(shapeResult({ reply: text, confidence: 0.9 }, COMMAND_LIMITS, said).commands.length, 0, text);
  }
});

// CRD1128A02(G1): Azure는 지출이 월 정지선에 안 잡혀 레버를 켠 때만 부른다.
test("azure_fallback 기본 꺼짐: Bedrock이 실패해도 Azure를 부르지 않고, Azure뿐이면 503 on_device이며 잠금이 남지 않는다", async () => {
  const both = await owner({ bedrock: [503, 503] }, { ...BEDROCK, ...AZURE });
  const failed = await ask(both, command("메모해 줘"));
  assert.equal(failed.status, 502);
  assert.equal((await failed.json()).fallback, "on_device");
  assert.equal(both.up.calls.some((c) => c.kind === "azure"), false);
  const only = await owner({}, AZURE);
  for (let i = 0; i < 2; i++) {
    const response = await ask(only, command(`질문 ${i}`));
    assert.equal(response.status, 503, "두 번째도 429(동시 1건)가 아니다");
    assert.deepEqual(await response.json(), { error: "ai_unavailable", fallback: "on_device" });
  }
  assert.equal(only.up.calls.some((c) => c.kind === "azure"), false);
  assert.deepEqual(checkConfigPatch({ azure_fallback: true }), { value: { azure_fallback: true } });
  assert.ok(checkConfigPatch({ azure_fallback: 1 }).errors);
});
