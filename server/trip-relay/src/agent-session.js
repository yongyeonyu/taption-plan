// AGT1208A01: 세션 Durable Object. Cloudflare Agents SDK의 「기존 프로젝트에 붙이기」 길(`Lifecycle.install(this)`)을 쓴다.
// 이 파일만 `cloudflare:workers`·`agents` 패키지를 읽는다. 배포 진입점은 `worker.js`이고, 노드 시험은 `index.js`·`agent-core.js`만 읽는다.
// 넣어 두는 것: 사용자 열쇠로 봉인한 대화 줄과 만료 시각뿐(연산은 `agent-core.js`의 SESSION_OPS). 기록 원문·열쇠는 두지 않는다.
import { DurableObject } from "cloudflare:workers";
import { Lifecycle } from "agents/lifecycle";
import { SESSION_OPS } from "./agent-core.js";

const EXPIRE_JOB = "expire";

export class AgentSession extends DurableObject {
  lifecycle = Lifecycle.install(this);

  /** 만료 알람. Lifecycle의 작업 줄에 하나만 둔다(같은 id는 덮어쓴다). */
  arm = (time) => this.lifecycle.jobs.push({ id: EXPIRE_JOB, fn: EXPIRE_JOB, time });

  async onRequest(request) {
    const op = SESSION_OPS[new URL(request.url).pathname.slice(1)];
    if (!op || request.method !== "POST") return new Response("unknown op", { status: 404 });
    const result = await op(this.ctx.storage, await request.json(), this.arm);
    return Response.json(result ?? {});
  }

  /** 끝난 세션만 지운다. 그 사이 이어진 세션이면 새 만료 시각으로 다시 건다. */
  async onJob() {
    const state = await SESSION_OPS.expire(this.ctx.storage, { now: Date.now() });
    return state.gone ? undefined : { rescheduleAt: state.expiresAt };
  }
}
