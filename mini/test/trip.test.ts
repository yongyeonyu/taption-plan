import { describe, expect, it } from 'vitest';
import { byDay, cleanTrip, dDay, dDayLabel, hasCoordinates, sortTrips, type Trip } from '../src/lib/trip';

const raw = {
  format: 'bokki-trip', version: 1, tripId: 'trip-1', title: '가짜 도시 여행', is_draft: true,
  items: [
    { id: 'b', type: 'meal', title: '가짜 라멘집', start: '2026-12-11T12:00', is_draft: true, latitude: 1.5, place: { name: '가짜 라멘집', address: '가짜 길 1', lat: 1 } },
    { id: 'a', type: 'flight', title: '출발', start: '2026-12-10T09:30' },
    { type: '모름', title: '산책', start: '2026-12-11' },
    { id: 'x', title: '날짜 없음', start: '내일' },
  ],
};

describe('여행 형식', () => {
  it('좌표와 모르는 칸을 버리고, 기간은 일정에서 채운다', () => {
    const trip = cleanTrip(raw)!;
    expect(hasCoordinates(raw)).toBe(true);
    expect(hasCoordinates(trip)).toBe(false);
    expect(JSON.stringify(trip)).not.toMatch(/is_draft|latitude/);
    expect(trip.items).toHaveLength(3);
    expect(trip.items[2]).toMatchObject({ id: 'i3', type: 'other' });
    expect([trip.startDate, trip.endDate]).toEqual(['2026-12-10', '2026-12-11']);
  });
  it('형식이 다르거나 쓸 일정이 없으면 null', () => {
    expect(cleanTrip(null)).toBeNull();
    expect(cleanTrip({ ...raw, version: 2 })).toBeNull();
    expect(cleanTrip({ ...raw, items: [{ title: 'x', start: '내일' }] })).toBeNull();
  });
  it('일자별 타임라인은 날짜·시각 순', () => {
    expect(byDay(cleanTrip(raw)!).map((d) => [d.day, d.items.map((i) => i.id)])).toEqual([['2026-12-10', ['a']], ['2026-12-11', ['i3', 'b']]]);
  });
  it('D-day: 남은 날, 여행 중, 다녀옴', () => {
    const t = { startDate: '2026-12-10', endDate: '2026-12-12' };
    expect(dDayLabel(dDay(t, '2026-12-08'))).toBe('D-2');
    expect(dDayLabel(dDay(t, '2026-12-11'))).toBe('여행 중');
    expect(dDayLabel(dDay(t, '2026-12-13'))).toBe('다녀옴');
  });
  it('목록: 예정은 가까운 순, 지난 여행은 최근 순', () => {
    const t = (id: string, s: string) => ({ ...cleanTrip(raw)!, tripId: id, startDate: s, endDate: s }) as Trip;
    const { upcoming, past } = sortTrips([t('far', '2027-03-01'), t('old', '2026-01-01'), t('near', '2026-12-20'), t('recent', '2026-11-01')], '2026-12-08');
    expect(upcoming.map((x) => x.tripId)).toEqual(['near', 'far']);
    expect(past.map((x) => x.tripId)).toEqual(['recent', 'old']);
  });
});
