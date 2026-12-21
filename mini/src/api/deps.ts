import { anonymousAuthCode } from '../sdk';
import { relayBase, type RelayDeps } from './relay';
import { createSession } from './session';

const base = relayBase(import.meta.env.VITE_RELAY_BASE as string | undefined);
const request: typeof fetch = (input, init) => fetch(input, init);
export const relayDeps: RelayDeps = {
  base,
  fetch: request,
  session: createSession({ base, fetch: request, issueCode: anonymousAuthCode }),
};
