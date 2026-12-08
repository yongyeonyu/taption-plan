import { newId } from '../lib/id';
import { cleanTrip, type Trip } from '../lib/trip';
import { relay, type RelayDeps } from './relay';

export const DRAFT_TEXT_LIMIT = 300;

export interface DraftRequest {
  format: 'bokki-ai-command';
  version: 1;
  reqId: string;
  text: string;
  route: { decided: 'server'; reason: 'travel' };
  context: { today: string; timeZone: string; language: 'korean' };
}

/** 한 문장 → 서버 AI 요청. reqId는 부르는 쪽이 만들어 들고 있다(같은 요청을 다시 보내도 서버가 한 번만 처리한다). */
export function draftRequest(text: string, reqId: string, today: string, timeZone: string): DraftRequest {
  return {
    format: 'bokki-ai-command', version: 1, reqId, text: text.trim().slice(0, DRAFT_TEXT_LIMIT),
    route: { decided: 'server', reason: 'travel' }, context: { today, timeZone, language: 'korean' },
  };
}

export interface DraftResult { reply: string; trip: Trip | null }

/** 응답에서 답 글과 여행 초안을 꺼낸다. 초안은 draft.trip에 온다(확인 전 표시 is_draft는 화면에서 떼어 낸다). */
export function readDraft(body: unknown): DraftResult {
  const value = (body ?? {}) as { reply?: unknown; draft?: { trip?: unknown } };
  return { reply: typeof value.reply === 'string' ? value.reply.slice(0, 2000) : '', trip: cleanTrip(value.draft?.trip) };
}

export async function requestDraft(deps: RelayDeps, text: string, reqId: string, today: string, timeZone: string): Promise<DraftResult> {
  return readDraft(await relay<unknown>(deps, 'POST', '/ai/command', draftRequest(text, reqId, today, timeZone)));
}

export const newRequestId = () => newId('req');
