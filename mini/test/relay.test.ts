import { describe, expect, it } from 'vitest';
import { draftRequest, readDraft, requestDraft } from '../src/api/ai';
import { fetchPlan } from '../src/api/plan';
import { RelayFailure, privacyProblem, relay, relayBase, type RelayDeps } from '../src/api/relay';
import { newId } from '../src/lib/id';

const BASE = 'https://relay.example';
function deps(reply: (url: string, init: RequestInit) => Response | Promise<Response>, token: string | null = 'session-token'): RelayDeps & { calls: { url: string; init: RequestInit }[] } {
  const calls: { url: string; init: RequestInit }[] = [];
  return { base: BASE, session: { token: async () => { if (!token) throw new RelayFailure('no_key'); return token; }, invalidate() {} }, calls, fetch: (async (url: string, init: RequestInit) => { calls.push({ url, init }); return reply(url, init); }) as unknown as typeof fetch };
}
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });
const trip = { format: 'bokki-trip', version: 1, tripId: 't1', title: '가짜 여행', items: [{ id: 'a', type: 'activity', title: '가짜 전망대', start: '2026-12-10T19:00' }] };

describe('중계 서버 호출', () => {
  it('주소는 https만 받는다', () => {
    expect(relayBase(' https://relay.example/ ')).toBe(BASE);
    expect(relayBase('http://relay.example')).toBe('');
    expect(relayBase('https:relay.example')).toBe('');
    expect(relayBase(undefined)).toBe('');
    expect(relayBase('https://user@relay.example')).toBe('');
    expect(relayBase('https://relay.example?elsewhere=1')).toBe('');
  });
  it('Bearer 세션만 붙이고 쿠키는 쓰지 않는다. 주소·세션이 없으면 부르지 않는다', async () => {
    const d = deps(() => json(trip));
    expect((await fetchPlan(d))?.tripId).toBe('t1');
    expect(d.calls[0].url).toBe(`${BASE}/plan`);
    expect(d.calls[0].init).toMatchObject({ method: 'GET', credentials: 'omit', headers: { Authorization: 'Bearer session-token' }, redirect: 'error', cache: 'no-store' });
    const noKey = deps(() => json(trip), null);
    await expect(fetchPlan(noKey)).rejects.toMatchObject({ reason: 'no_key' });
    await expect(relay({ ...d, base: '' }, 'GET', '/plan')).rejects.toMatchObject({ reason: 'not_configured' });
    expect(noKey.calls).toHaveLength(0);
  });
  it('받아 둔 여행이 없으면(204) null, 실패는 사유로 나눈다', async () => {
    expect(await fetchPlan(deps(() => new Response(null, { status: 204 })))).toBeNull();
    for (const [status, reason] of [[401, 'unauthorized'], [429, 'quota'], [503, 'unavailable'], [400, 'bad_request']] as const) {
      await expect(fetchPlan(deps(() => json({ error: 'x' }, status)))).rejects.toMatchObject({ reason, status });
    }
    await expect(fetchPlan(deps(() => { throw new TypeError('network'); }))).rejects.toBeInstanceOf(RelayFailure);
  });
  it('좌표·카드번호·주민번호 모양이 든 본문은 보내지 않는다', async () => {
    expect(privacyProblem({ text: '도쿄 3박 4일' })).toBeNull();
    expect(privacyProblem({ place: { lat: 1.5 } })).toBe('coordinates');
    expect(privacyProblem({ text: '카드 1234 5678 9012 3456' })).toBe('card');
    expect(privacyProblem({ text: '900101-1234567' })).toBe('rrn');
    const d = deps(() => json({}));
    const blocked = [
      { text: 'x', location: { latitude: 1 } },
      { text: '1.123, 2.456으로 가는 일정' },
      { text: '1.123\n2.456' },
      { text: '1° 23′' },
      { text: 'https://maps.example/?q=1.2%2C2.3' },
      { text: '900101 - 5234567' },
    ];
    for (const body of blocked) {
      await expect(relay(d, 'POST', '/ai/command', body)).rejects.toMatchObject({ reason: 'privacy_blocked' });
    }
    expect(d.calls).toHaveLength(0);
  });
});

describe('AI 일정 초안', () => {
  it('요청 모양: 서버 계약 그대로, 좌표 없음, 사유는 travel', () => {
    const reqId = newId('req');
    expect(reqId).toMatch(/^req_[23456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz]{16}$/);
    const body = draftRequest('  도쿄 3박 4일, 야경이랑 라멘 중심  ', reqId, '2026-12-08', 'Asia/Seoul');
    expect(body).toEqual({
      format: 'bokki-ai-command', version: 1, reqId, text: '도쿄 3박 4일, 야경이랑 라멘 중심',
      route: { decided: 'server', reason: 'travel' }, context: { today: '2026-12-08', timeZone: 'Asia/Seoul', language: 'korean' },
    });
    expect(privacyProblem(body)).toBeNull();
  });
  it('응답에서 초안을 꺼내고 확인 전 표시(is_draft)는 뗀다. 초안이 없으면 답 글만', () => {
    const draft = { is_draft: true, trip: { ...trip, is_draft: true, items: trip.items.map((i) => ({ ...i, is_draft: true })) } };
    const found = readDraft({ reply: '초안이에요.', draft });
    expect(found.reply).toBe('초안이에요.');
    expect(JSON.stringify(found.trip)).not.toContain('is_draft');
    expect(readDraft({ reply: '기간을 알려 주세요.' })).toEqual({ reply: '기간을 알려 주세요.', trip: null });
    expect(readDraft(null)).toEqual({ reply: '', trip: null });
  });
  it('같은 reqId로 다시 보내면 본문이 같다(서버가 한 번만 처리하도록)', async () => {
    const d = deps(() => json({ reply: 'ok', draft: { trip } }));
    await requestDraft(d, '도쿄 3박 4일', 'req_AAAAAAAAAAAAAAAA', '2026-12-08', 'Asia/Seoul');
    await requestDraft(d, '도쿄 3박 4일', 'req_AAAAAAAAAAAAAAAA', '2026-12-08', 'Asia/Seoul');
    expect(d.calls[0].init.body).toBe(d.calls[1].init.body);
    expect(JSON.parse(d.calls[0].init.body as string).reqId).toBe('req_AAAAAAAAAAAAAAAA');
  });
});
