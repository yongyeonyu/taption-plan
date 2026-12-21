// 중계 서버 호출은 이 파일 하나를 지난다. HTTPS만, 쿠키 없음, 인증은 Authorization의 서버 세션 토큰만 쓴다.
// 서버 주소는 빌드 변수(VITE_RELAY_BASE)로만 받는다(공개 저장소에 적지 않는다).
import { hasCoordinates } from '../lib/trip';
import type { SessionProvider } from './session';

export type RelayError = 'not_configured' | 'update_app' | 'no_key' | 'offline' | 'unauthorized' | 'quota' | 'unavailable' | 'bad_request' | 'privacy_blocked';
export class RelayFailure extends Error {
  constructor(public reason: RelayError, public status = 0) { super(reason); }
}
export const RELAY_MESSAGE: Record<RelayError, string> = {
  not_configured: '서버 연결이 아직 준비되지 않았어요.',
  update_app: '토스 앱을 업데이트하면 AI 일정 만들기를 쓸 수 있어요.',
  no_key: '사용자 확인을 하지 못했어요. 잠시 뒤 다시 시도해 주세요.',
  offline: '인터넷 연결을 확인해 주세요.',
  unauthorized: '사용자 확인에 실패했어요. 다시 시도해 주세요.',
  quota: '이번 주 AI 사용 횟수를 모두 썼어요.',
  unavailable: '서버가 잠시 응답하지 않아요. 잠시 뒤 다시 시도해 주세요.',
  bad_request: '요청을 처리하지 못했어요.',
  privacy_blocked: '보낼 수 없는 정보가 들어 있어 요청을 멈췄어요.',
};

// 카드번호(13~19자리)·주민번호 모양은 서버로 보내지 않는다.
const CARD = /(?:\d[ -]?){13,19}/, RRN = /\d{6}\s*-?\s*[1-8]\d{6}/;
export function privacyProblem(body: unknown): 'coordinates' | 'card' | 'rrn' | null {
  if (hasCoordinates(body)) return 'coordinates';
  const text = JSON.stringify(body ?? '');
  if (RRN.test(text)) return 'rrn';
  return CARD.test(text) ? 'card' : null;
}

export interface RelayDeps { base: string; session: SessionProvider; fetch: typeof fetch }

export function relayBase(raw: string | undefined): string {
  const base = (raw ?? '').trim().replace(/\/+$/, '');
  try {
    const parsed = new URL(base);
    return /^https:\/\//i.test(base) && parsed.protocol === 'https:' && !parsed.username && !parsed.password && !parsed.search && !parsed.hash
      ? parsed.href.replace(/\/+$/, '') : '';
  } catch { return ''; }
}

export function reasonFor(status: number): RelayError {
  if (status === 401 || status === 403) return 'unauthorized';
  if (status === 429) return 'quota';
  return status >= 500 ? 'unavailable' : 'bad_request';
}

/** JSON 요청 한 번. 다시 시도하지 않는다(재시도는 부르는 쪽이 사용자 동작으로만). */
export async function relay<T>(deps: RelayDeps, method: 'GET' | 'POST', path: string, body?: unknown): Promise<T | null> {
  if (!deps.base) throw new RelayFailure('not_configured');
  if (body !== undefined && privacyProblem(body)) throw new RelayFailure('privacy_blocked');
  const token = await deps.session.token();
  let response: Response;
  try {
    response = await deps.fetch(`${deps.base}${path}`, {
      method, credentials: 'omit', redirect: 'error', cache: 'no-store',
      headers: { Authorization: `Bearer ${token}`, ...(body !== undefined ? { 'content-type': 'application/json' } : {}) },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
  } catch { throw new RelayFailure('offline'); }
  if (response.status === 204) return null;
  if (response.status === 401) deps.session.invalidate(token);
  if (!response.ok) throw new RelayFailure(reasonFor(response.status), response.status);
  try { return (await response.json()) as T; } catch { throw new RelayFailure('unavailable', response.status); }
}
