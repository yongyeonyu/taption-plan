import { anonKey } from '../sdk';
import { relayBase, type RelayDeps } from './relay';

export const relayDeps: RelayDeps = {
  base: relayBase(import.meta.env.VITE_RELAY_BASE as string | undefined),
  key: async () => { const found = await anonKey(); return found.ok ? found.hash : null; },
  fetch: (input, init) => fetch(input, init),
};
