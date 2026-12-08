// RVQ1208A01: 「내가 BMW 매장에 언제 갔지」가 장소 찾기로 가서 엉뚱한 답이 나온 일.
import assert from "node:assert/strict";
import test from "node:test";
import { commandPrompt, shapeResult, visitAsRecords } from "../src/ai-gateway.js";

const places = (query) => ({ reply: "찾아볼게요.", intent: "search", confidence: 0.9, search: { scope: "places", query } });

test("내가 다녀온 때를 묻는 말은 장소 찾기 대신 기기 기록 찾기로 바뀐다", () => {
  const out = shapeResult(places("BMW 매장"), undefined, "내가 BMW 매장에 언제 갔지");
  assert.deepEqual(out.search, { scope: "records", query: "BMW", record: { kind: "activity", aggregation: "list", keyword: "BMW" } });
  for (const text of ["스타벅스 마지막으로 간 게 언제야", "이케아 가본 적 있나", "When did I go to IKEA?"]) {
    assert.equal(shapeResult(places("이케아"), undefined, text).search.scope, "records", text);
  }
});

test("장소를 찾는 말은 그대로 장소 찾기", () => {
  for (const text of ["근처 BMW 매장 어디야", "BMW 매장 찾아줘", "내일 이케아 갈 건데 몇 시에 열어?"]) {
    assert.equal(shapeResult(places("BMW 매장"), undefined, text).search.scope, "places", text);
  }
  assert.equal(visitAsRecords(undefined, "언제 갔지"), undefined);
  const records = { scope: "records", query: "병원" };
  assert.equal(visitAsRecords(records, "병원 언제 갔지"), records);
});

test("기록에 없는 방문을 말하지 말고, 반박하면 되풀이하지 않는다는 규칙이 프롬프트에 있다", () => {
  const prompt = commandPrompt({});
  assert.match(prompt, /When did I go to X is always scope records/);
  assert.match(prompt, /Never say the user went to, visited or did something unless/);
  assert.match(prompt, /do not repeat it/);
});
