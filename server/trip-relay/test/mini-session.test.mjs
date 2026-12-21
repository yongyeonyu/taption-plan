import assert from "node:assert/strict";
import test from "node:test";
import { handle } from "../src/index.js";
import { miniSessionOwner } from "../src/mini-session.js";
import { makeEnv } from "./fakes.mjs";

const base = "https://relay.example";
const settings = { TOSS_MINI_OWNER_SECRET: "local-only-".repeat(4), TOSS_AIT_API_ORIGIN: "https://partner.example" };
const post = (env, body) => handle(new Request(base + "/mini/session", { method: "POST", body: JSON.stringify(body) }), env);
const request = (path, token, method = "GET", body) => new Request(base + path,
  { method, headers: { authorization: "Bearer " + token }, body: body && JSON.stringify(body) });

test("일회용 코드 교환과 동일 사용자 재방문, 계정 격리와 10분 만료", async () => {
  const codes = new Map([["first", "user-A"], ["return", "user-A"], ["other", "user-B"]]);
  let calls = 0;
  const { env, clock } = makeEnv({ ...settings, TOSS_AIT_CERT: { fetch: async (url, init) => {
    calls++;
    assert.equal(url, settings.TOSS_AIT_API_ORIGIN + "/api-partner/v1/apps-in-toss/users/anon-key/exchange");
    assert.equal(init.method, "POST");
    assert.equal(init.redirect, "error");
    const { code } = JSON.parse(init.body);
    const anonKey = codes.get(code);
    codes.delete(code);
    return Response.json(anonKey ? { resultType: "SUCCESS", success: { anonKey } }
      : { resultType: "FAIL", error: { errorCode: "4011" } });
  } } });
  const sessions = [];
  const owners = [];
  for (const code of ["first", "return", "other"]) {
    const response = await post(env, { code });
    assert.equal(response.status, 200);
    const { sessionToken, expiresIn } = await response.json();
    assert.equal(expiresIn, 600);
    sessions.push(sessionToken);
    const get = request("/plan", sessionToken);
    owners.push(await miniSessionOwner(get, env, clock.now));
    assert.equal((await handle(get, env)).status, 204);
  }
  assert.equal(owners[0], owners[1]);
  assert.notEqual(owners[0], owners[2]);
  assert.notEqual(sessions[0], sessions[1]);
  const plan = { format: "bokki-trip", version: 1, tripId: "sample", title: "가짜 여행",
    items: [{ id: "one", type: "sight", title: "가짜 장소" }] };
  assert.equal((await handle(request("/plan", owners[0], "POST", plan), env)).status, 201);
  assert.equal((await (await handle(request("/plan", sessions[1]), env)).json()).title, plan.title);
  assert.equal((await handle(request("/plan", sessions[2]), env)).status, 204);
  assert.equal(calls, 3);
  const badRoute = await handle(request("/ai/command", sessions[0], "POST", { route: { reason: "edit" } }), env);
  assert.equal(badRoute.status, 400);
  for (const [path, method] of [["/plan", "DELETE"], ["/activity", "GET"], ["/register", "POST"]]) {
    assert.equal((await handle(request(path, sessions[0], method), env)).status, 401);
  }
  assert.equal((await post(env, { code: "first" })).status, 401);
  clock.now += 600_000;
  assert.equal((await handle(request("/plan", sessions[0]), env)).status, 401);
  const stored = JSON.stringify([...env.PLANS.map]);
  for (const raw of [...sessions, ...owners, "user-A", "user-B"]) assert.ok(!stored.includes(raw));
});

test("인증서·서버 설정 누락과 상류 장애 시 세션이 없고 진단 응답을 노출하지 않는다", async () => {
  for (const [extra, status] of [
    [{}, 503],
    [{ ...settings, TOSS_AIT_CERT: { fetch: async () => { throw Error("upstream detail"); } } }, 503],
    [{ ...settings, TOSS_AIT_CERT: { fetch: async () => Response.json({ resultType: "FAIL", error: { errorCode: "4095" } }) } }, 429],
    [{ ...settings, TOSS_AIT_CERT: { fetch: async () => Response.json({ resultType: "SUCCESS", success: {} }) } }, 503],
  ]) {
    const { env } = makeEnv(extra);
    const response = await post(env, { code: "unused" });
    assert.equal(response.status, status);
    assert.equal(env.PLANS.writes, 0);
    assert.ok(!(await response.text()).includes("upstream detail"));
  }
});
