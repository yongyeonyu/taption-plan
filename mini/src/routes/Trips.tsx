import { Button } from '@toss/tds-mobile';
import { useEffect, useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { relayDeps } from '../api/deps';
import { fetchPlan } from '../api/plan';
import { dDay, dDayLabel, localToday, sortTrips, type Trip } from '../lib/trip';
import { localStore } from '../store/local';

/** S1 여행 목록. 이 기기 사본을 먼저 보여 주고, 서버가 받아 둔 여행이 있으면 조용히 더한다(실패해도 화면은 그대로). */
export function Trips() {
  const [trips, setTrips] = useState<Trip[] | null>(null);
  const navigate = useNavigate();
  const today = localToday();

  useEffect(() => {
    let alive = true;
    const store = localStore();
    (async () => {
      const local = await store.trips().catch(() => []);
      if (alive) setTrips(local);
      try {
        const received = await fetchPlan(relayDeps);
        if (!received) return;
        await store.saveTrip(received);
        if (alive) setTrips(await store.trips());
      } catch { /* 서버가 없어도 이 기기 사본으로 쓴다 */ }
    })();
    return () => { alive = false; };
  }, []);

  const { upcoming, past } = sortTrips(trips ?? [], today);
  const card = (trip: Trip) => {
    const n = dDay(trip, today);
    return (
      <Link key={trip.tripId} to={`/trips/${encodeURIComponent(trip.tripId)}`} className="card">
        <div className="row">
          <strong>{trip.title}</strong>
          <span className={`badge${n !== null && n < 0 ? ' past' : ''}`}>{dDayLabel(n)}</span>
        </div>
        <p className="sub">{trip.startDate} ~ {trip.endDate} · 일정 {trip.items.length}개</p>
      </Link>
    );
  };

  return (
    <main>
      <h1>내 여행</h1>
      {trips !== null && trips.length === 0 && (
        <div className="empty">
          <p>아직 여행이 없어요.</p>
          <p>가고 싶은 곳을 한 문장으로 적으면 일정 초안을 만들어 드려요.</p>
        </div>
      )}
      {upcoming.length > 0 && <h2>예정</h2>}
      {upcoming.map(card)}
      {past.length > 0 && <h2>지난 여행</h2>}
      {past.map(card)}
      <div className="stack">
        <Button onClick={() => navigate('/trips/new')}>AI로 일정 초안 만들기</Button>
      </div>
    </main>
  );
}
