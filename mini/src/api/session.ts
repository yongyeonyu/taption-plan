import { RelayFailure, reasonFor } from './relay';
import type { AnonCode } from '../sdk';

export interface SessionProvider {
  token(): Promise<string>;
  invalidate(token: string): void;
}

interface SessionDeps {
  base: string;
  issueCode(): Promise<AnonCode>;
  fetch: typeof fetch;
  now?: () => number;
}

/** 교환 중 요청만 합치고 발급된 세션 토큰은 메모리에만 둔다. 인증 코드는 한 번만 보낸다. */
export function createSession(deps: SessionDeps): SessionProvider {
  const now = deps.now ?? Date.now;
  let cached: { token: string; expiresAt: number } | null = null;
  let pending: Promise<string> | null = null;

  async function exchange(): Promise<string> {
    if (!deps.base) throw new RelayFailure('not_configured');
    const issued = await deps.issueCode();
    if (!issued.ok) throw new RelayFailure(issued.reason === 'update_app' ? 'update_app' : 'no_key');
    const startedAt = now();
    let response: Response;
    try {
      response = await deps.fetch(`${deps.base}/mini/session`, {
        method: 'POST', credentials: 'omit', redirect: 'error', cache: 'no-store',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ code: issued.code }),
      });
    } catch { throw new RelayFailure('offline'); }
    if (!response.ok) throw new RelayFailure(reasonFor(response.status), response.status);
    let body: unknown;
    try { body = await response.json(); } catch { throw new RelayFailure('unavailable', response.status); }
    const { sessionToken, expiresIn } = (body ?? {}) as { sessionToken?: unknown; expiresIn?: unknown };
    if (typeof sessionToken !== 'string' || !/^[A-Za-z0-9._~+/-]+=*$/.test(sessionToken) ||
        typeof expiresIn !== 'number' || !Number.isInteger(expiresIn) || expiresIn <= 0 || expiresIn > 600) {
      throw new RelayFailure('unavailable', response.status);
    }
    const expiresAt = startedAt + expiresIn * 1000;
    if (expiresAt <= now()) throw new RelayFailure('unauthorized');
    cached = { token: sessionToken, expiresAt };
    return sessionToken;
  }

  return {
    token() {
      if (cached && cached.expiresAt > now() + 5000) return Promise.resolve(cached.token);
      cached = null;
      if (!pending) pending = exchange().finally(() => { pending = null; });
      return pending;
    },
    invalidate(token) {
      if (cached?.token === token) cached = null;
    },
  };
}
