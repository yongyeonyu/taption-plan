import { cleanTrip, type Trip } from '../lib/trip';
import { relay, type RelayDeps } from './relay';

/** 서버가 받아 둔 여행(없으면 null). 서버는 3일 뒤 지우므로 받으면 이 기기에 사본을 남긴다. */
export async function fetchPlan(deps: RelayDeps): Promise<Trip | null> {
  return cleanTrip(await relay<unknown>(deps, 'GET', '/plan'));
}
