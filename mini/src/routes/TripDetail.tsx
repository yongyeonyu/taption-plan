import { Button } from '@toss/tds-mobile';
import { useEffect, useState } from 'react';
import { useNavigate, useParams } from 'react-router-dom';
import { TYPE_LABEL, byDay, dDay, dDayLabel, localToday, timeOf, type Trip } from '../lib/trip';
import { localStore } from '../store/local';

export function TripTimeline({ trip }: { trip: Trip }) {
  return (
    <>
      {byDay(trip).map(({ day, items }) => (
        <section key={day}>
          <h2>{day}</h2>
          <div className="card">
            {items.map((item) => (
              <div className="item" key={item.id}>
                <span className="time">{timeOf(item.start) || TYPE_LABEL[item.type]}</span>
                <div>
                  <strong>{item.title}</strong>
                  <p className="sub">{[timeOf(item.start) ? TYPE_LABEL[item.type] : '', item.place?.name].filter(Boolean).join(' · ')}</p>
                  {item.note && <p className="sub">{item.note}</p>}
                </div>
              </div>
            ))}
          </div>
        </section>
      ))}
    </>
  );
}

/** S1 여행 상세: 일자별 타임라인(읽기 전용). */
export function TripDetail() {
  const { tripId = '' } = useParams();
  const [trip, setTrip] = useState<Trip | null | undefined>(undefined);
  const navigate = useNavigate();

  useEffect(() => {
    let alive = true;
    localStore().trip(tripId).then((found) => { if (alive) setTrip(found); }).catch(() => { if (alive) setTrip(null); });
    return () => { alive = false; };
  }, [tripId]);

  if (trip === undefined) return <main />;
  if (trip === null) return <main><div className="empty"><p>이 여행을 찾지 못했어요.</p></div></main>;
  const n = dDay(trip, localToday());
  return (
    <main>
      <div className="row">
        <h1>{trip.title}</h1>
        <span className={`badge${n !== null && n < 0 ? ' past' : ''}`}>{dDayLabel(n)}</span>
      </div>
      <p className="sub">{trip.startDate} ~ {trip.endDate}</p>
      <TripTimeline trip={trip} />
      <div className="stack">
        <Button onClick={() => navigate(`/trips/${encodeURIComponent(trip.tripId)}/ledger`)}>여행 가계부</Button>
      </div>
    </main>
  );
}
