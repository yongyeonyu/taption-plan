import { describe, expect, it, vi } from 'vitest';
import { fetchPlan } from '../src/api/plan';
import { createSession } from '../src/api/session';
import type { AnonCode } from '../src/sdk';

const base = 'https://relay.example';
const response = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status });

function setup(handler?: (input: string, init: RequestInit) => Response | Promise<Response>) {
  let time = 1000;
  let code = 0;
  let token = 0;
  const issueCode = vi.fn(async (): Promise<AnonCode> => ({ ok: true, code: `one-time-${++code}` }));
  const fetch = vi.fn(async (input: string, init: RequestInit) => handler?.(input, init)
    ?? response({ sessionToken: `session-${++token}`, expiresIn: 600 }));
  const session = createSession({ base, issueCode, fetch: fetch as unknown as typeof globalThis.fetch, now: () => time });
  return { base, issueCode, fetch, session, setTime: (next: number) => { time = next; } };
}

describe('미니앱 일회용 인증 코드 교환', () => {
  it('동시 호출은 한 코드만 발급하고 세션만 만료 전 재사용한다', async () => {
    const d = setup();
    await expect(Promise.all([d.session.token(), d.session.token()])).resolves.toEqual(['session-1', 'session-1']);
    expect(d.issueCode).toHaveBeenCalledTimes(1);
    expect(d.fetch).toHaveBeenCalledTimes(1);
    expect(d.fetch).toHaveBeenCalledWith(`${base}/mini/session`, {
      method: 'POST', credentials: 'omit', redirect: 'error', cache: 'no-store',
      headers: { 'content-type': 'application/json' }, body: JSON.stringify({ code: 'one-time-1' }),
    });
    d.setTime(20_000);
    expect(await d.session.token()).toBe('session-1');
    d.setTime(601_001);
    expect(await d.session.token()).toBe('session-2');
    expect(d.fetch.mock.calls[1][1].body).toBe(JSON.stringify({ code: 'one-time-2' }));
  });

  it('교환 실패 후 연속 사용자 요청은 새 코드를 받고 이전 코드로 재시도하지 않는다', async () => {
    for (const [status, reason] of [[401, 'unauthorized'], [503, 'unavailable']] as const) {
      let first = true;
      const d = setup(() => {
        if (first) { first = false; return response({}, status); }
        return response({ sessionToken: 'new-session', expiresIn: 600 });
      });
      await expect(d.session.token()).rejects.toMatchObject({ reason, status });
      expect(d.issueCode).toHaveBeenCalledTimes(1);
      expect(d.fetch).toHaveBeenCalledTimes(1);
      await expect(d.session.token()).resolves.toBe('new-session');
      expect(d.fetch.mock.calls[1][1].body).toBe(JSON.stringify({ code: 'one-time-2' }));
    }
  });

  it('실제 자료 요청의 401은 세션만 지우고 계정 요청을 자동으로 다시 보내지 않는다', async () => {
    let exchanged = 0;
    let denied = true;
    const d = setup((input) => {
      if (input.endsWith('/mini/session')) return response({ sessionToken: `session-${++exchanged}`, expiresIn: 600 });
      if (denied) { denied = false; return response({ error: 'anon_invalid' }, 401); }
      return new Response(null, { status: 204 });
    });
    const deps = { ...d, fetch: d.fetch as unknown as typeof globalThis.fetch };
    await expect(fetchPlan(deps)).rejects.toMatchObject({ reason: 'unauthorized' });
    expect(d.fetch).toHaveBeenCalledTimes(2);
    expect(d.fetch.mock.calls[1][1].headers).toEqual({ Authorization: 'Bearer session-1' });
    await expect(fetchPlan(deps)).resolves.toBeNull();
    expect(d.fetch.mock.calls[3][1].headers).toEqual({ Authorization: 'Bearer session-2' });
    d.session.invalidate('session-1'); // 늦게 도착한 옛 요청의 401은 새 세션을 지우지 않는다.
    expect(await d.session.token()).toBe('session-2');
    expect(exchanged).toBe(2);
  });

  it('서버 설정이나 SDK 지원이 없으면 교환하지 않고 사용자에게 결과를 알려 준다', async () => {
    const d = setup();
    const missing = createSession({ base: '', issueCode: d.issueCode, fetch: d.fetch as unknown as typeof globalThis.fetch });
    await expect(missing.token()).rejects.toMatchObject({ reason: 'not_configured' });
    expect(d.issueCode).not.toHaveBeenCalled();
    d.issueCode.mockResolvedValueOnce({ ok: false, reason: 'update_app' });
    await expect(d.session.token()).rejects.toMatchObject({ reason: 'update_app' });
    expect(d.fetch).not.toHaveBeenCalled();
  });

  it('형식이 잘못되거나 시간이 지난 응답은 세션으로 쓰지 않는다', async () => {
    for (const body of [{ sessionToken: 'bad token', expiresIn: 600 }, { sessionToken: 'token', expiresIn: 0 }, { anonKey: 'key' }]) {
      const d = setup(() => response(body));
      await expect(d.session.token()).rejects.toMatchObject({ reason: 'unavailable' });
    }
    const d = setup(() => { d.setTime(3000); return response({ sessionToken: 'late', expiresIn: 1 }); });
    await expect(d.session.token()).rejects.toMatchObject({ reason: 'unauthorized' });
  });
});
