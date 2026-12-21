// bokki-trip v1: 중계 서버 `validate.js`의 isTripPlan과 같은 계약. 좌표 칸은 읽지도 쓰지도 않는다.
export const ITEM_TYPES = ['flight', 'lodging', 'activity', 'meal', 'transport', 'other'] as const;
export type ItemType = (typeof ITEM_TYPES)[number];

export interface TripItem {
  id: string;
  type: ItemType;
  title: string;
  start: string; // YYYY-MM-DD 또는 YYYY-MM-DDTHH:mm…
  end?: string;
  place?: { name: string; address?: string };
  note?: string;
}
export interface Trip {
  format: 'bokki-trip';
  version: 1;
  tripId: string;
  title: string;
  startDate?: string;
  endDate?: string;
  items: TripItem[];
}

const DAY = /^\d{4}-\d{2}-\d{2}/;
const COORDINATE_KEY = /^(lat|lng|lon|latitude|longitude|coordinate|coordinates|location)$/i;
// iOS AI 연결과 같은 좌표 표현을 자유 입력에서도 보내기 전에 검사한다.
const COORDINATE_PATTERNS = [
  /-?\d{1,3}\.\d{3,}\s*[,/\s]\s*-?\d{1,3}\.\d{3,}/,
  /\d{1,3}\s*°\s*\d{1,2}\s*['′]/,
  /(?:[?&](?:q|ll|sll|center|query|daddr|saddr|destination|origin)=|@)-?\d{1,3}\.\d+\s*(?:,|%2C)\s*-?\d{1,3}\.\d+/i,
];

export function isTrip(value: unknown): value is Trip {
  const v = value as Trip | null;
  return v?.format === 'bokki-trip' && v.version === 1 && typeof v.tripId === 'string' && typeof v.title === 'string'
    && Array.isArray(v.items) && v.items.length > 0 && v.items.length <= 500;
}

/** 서버·AI가 준 여행을 화면이 쓰는 모양으로 다듬는다. 모르는 칸과 좌표 칸은 버린다. 못 쓰면 null. */
export function cleanTrip(value: unknown): Trip | null {
  if (!isTrip(value)) return null;
  const items: TripItem[] = [];
  for (const raw of value.items as unknown as Record<string, unknown>[]) {
    if (!raw || typeof raw.title !== 'string' || typeof raw.start !== 'string' || !DAY.test(raw.start)) continue;
    const item: TripItem = {
      id: typeof raw.id === 'string' && raw.id ? raw.id : `i${items.length + 1}`,
      type: (ITEM_TYPES as readonly string[]).includes(raw.type as string) ? (raw.type as ItemType) : 'other',
      title: raw.title.slice(0, 200),
      start: raw.start,
    };
    if (typeof raw.end === 'string' && DAY.test(raw.end)) item.end = raw.end;
    if (typeof raw.note === 'string') item.note = raw.note.slice(0, 1000);
    const place = raw.place as { name?: unknown; address?: unknown } | undefined;
    if (place && typeof place.name === 'string' && place.name) {
      item.place = { name: place.name.slice(0, 200) };
      if (typeof place.address === 'string') item.place.address = place.address.slice(0, 200);
    }
    items.push(item);
  }
  if (!items.length) return null;
  const days = items.map((i) => i.start.slice(0, 10)).sort();
  const pick = (v: unknown, fallback: string) => (typeof v === 'string' && DAY.test(v) ? v.slice(0, 10) : fallback);
  return {
    format: 'bokki-trip', version: 1, tripId: value.tripId.slice(0, 100), title: value.title.slice(0, 200),
    startDate: pick(value.startDate, days[0]), endDate: pick(value.endDate, days[days.length - 1]), items,
  };
}

/** 필드와 글 속 좌표를 기기 밖으로 보내기 전에 확인한다. */
export function hasCoordinates(value: unknown): boolean {
  if (typeof value === 'string') return COORDINATE_PATTERNS.some(pattern => pattern.test(value));
  if (Array.isArray(value)) return value.some(hasCoordinates);
  if (!value || typeof value !== 'object') return false;
  return Object.entries(value).some(([key, v]) => COORDINATE_KEY.test(key) || hasCoordinates(v));
}

const dayNumber = (day: string) => Math.floor(Date.parse(`${day.slice(0, 10)}T00:00:00Z`) / 86_400_000);

/** 오늘 기준 며칠 남았나. 여행 중이면 0, 끝났으면 음수. */
export function dDay(trip: Pick<Trip, 'startDate' | 'endDate'>, today: string): number | null {
  if (!trip.startDate) return null;
  const now = dayNumber(today), start = dayNumber(trip.startDate), end = dayNumber(trip.endDate ?? trip.startDate);
  if (now < start) return start - now;
  return now <= end ? 0 : end - now;
}
export function dDayLabel(n: number | null): string {
  if (n === null) return '';
  if (n > 0) return `D-${n}`;
  return n === 0 ? '여행 중' : '다녀옴';
}

/** 일자별 타임라인: 날짜 오름차순, 같은 날은 시작 시각 순. */
export function byDay(trip: Trip): { day: string; items: TripItem[] }[] {
  const map = new Map<string, TripItem[]>();
  for (const item of [...trip.items].sort((a, b) => a.start.localeCompare(b.start))) {
    const day = item.start.slice(0, 10);
    map.set(day, [...(map.get(day) ?? []), item]);
  }
  return [...map.entries()].map(([day, items]) => ({ day, items }));
}

export const timeOf = (start: string) => (start.length >= 16 ? start.slice(11, 16) : '');
export const TYPE_LABEL: Record<ItemType, string> = { flight: '항공', lodging: '숙소', activity: '장소', meal: '식사', transport: '이동', other: '기타' };

/** 예정(가까운 순) 먼저, 지난 여행(최근 순)은 뒤. */
export function sortTrips(trips: Trip[], today: string): { upcoming: Trip[]; past: Trip[] } {
  const upcoming: Trip[] = [], past: Trip[] = [];
  for (const trip of trips) ((dDay(trip, today) ?? 0) >= 0 ? upcoming : past).push(trip);
  upcoming.sort((a, b) => (a.startDate ?? '').localeCompare(b.startDate ?? ''));
  past.sort((a, b) => (b.startDate ?? '').localeCompare(a.startDate ?? ''));
  return { upcoming, past };
}

export function localToday(now = new Date()): string {
  const p = (n: number) => String(n).padStart(2, '0');
  return `${now.getFullYear()}-${p(now.getMonth() + 1)}-${p(now.getDate())}`;
}
