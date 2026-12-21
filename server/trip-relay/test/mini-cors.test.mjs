import assert from "node:assert/strict";
import test from "node:test";
import { handle } from "../src/index.js";
import { makeEnv } from "./fakes.mjs";

const miniEnv = () => makeEnv({ TOSS_MINI_ORIGINS: ["apps", "private-apps", "web", "private-web"]
  .map(zone => `https://bokki-plan.${zone}.example`).join(",") }).env;
const preflight = (path, origin, method) => handle(new Request(`https://relay.example${path}`, {
  method: "OPTIONS", headers: { origin, "access-control-request-method": method,
    "access-control-request-headers": "authorization, content-type" },
}), miniEnv());

test("미니앱 등록 출처와 세 경로에서 필요한 메서드만 허용한다", async () => {
  for (const zone of ["apps", "private-apps", "web", "private-web"]) {
    const origin = `https://bokki-plan.${zone}.example`;
    for (const [path, method] of [["/plan", "GET"], ["/ai/command", "POST"], ["/mini/session", "POST"]]) {
      const response = await preflight(path, origin, method);
      assert.equal(response.status, 204);
      assert.equal(response.headers.get("access-control-allow-origin"), origin);
      assert.equal(response.headers.get("access-control-allow-methods"), method);
      assert.equal(response.headers.get("access-control-allow-headers"), "authorization, content-type");
      assert.equal(response.headers.has("access-control-allow-credentials"), false);
    }
  }
});

test("타 미니앱, 범위 밖 경로와 메서드는 공개하지 않는다", async () => {
  const origin = "https://bokki-plan.apps.example";
  for (const [path, source, method] of [["/plan", "https://other.apps.example", "GET"],
    ["/plan", origin, "POST"], ["/memo", origin, "GET"]]) {
    const response = await preflight(path, source, method);
    assert.equal(response.headers.get("access-control-allow-origin"), null);
  }
});

test("익명 키 검증을 쓸 수 없으면 세션 발급 실패를 미니앱이 읽는다", async () => {
  const origin = "https://bokki-plan.apps.example";
  const response = await handle(new Request("https://relay.example/mini/session", {
    method: "POST", headers: { origin },
  }), miniEnv());
  assert.equal(response.status, 503);
  assert.equal(response.headers.get("access-control-allow-origin"), origin);
  assert.deepEqual(await response.json(), { error: "toss_unavailable" });
});
