import { Button } from '@toss/tds-mobile';
import { useEffect, useRef, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { DRAFT_TEXT_LIMIT, newRequestId, requestDraft } from '../api/ai';
import { relayDeps } from '../api/deps';
import { RELAY_MESSAGE, RelayFailure } from '../api/relay';
import { localToday, type Trip } from '../lib/trip';
import { localStore } from '../store/local';
import { TripTimeline } from './TripDetail';

/** S2 AI 일정 초안: 한 문장 → 초안 확인 → 저장. 같은 글을 다시 보내면 같은 reqId를 써서 서버가 두 번 만들지 않는다. */
export function Draft() {
  const [text, setText] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  const [draft, setDraft] = useState<Trip | null>(null);
  const [reply, setReply] = useState('');
  const pending = useRef<{ text: string; reqId: string } | null>(null);
  const navigate = useNavigate();

  useEffect(() => {
    // 조용히 확인만 한다(창을 띄우지 않는다). 안 되면 안내 한 줄.
    let alive = true;
    relayDeps.session.token().catch((error) => {
      if (alive) setMessage(RELAY_MESSAGE[error instanceof RelayFailure ? error.reason : 'unavailable']);
    });
    return () => { alive = false; };
  }, []);

  const ask = async () => {
    const trimmed = text.trim();
    if (!trimmed || busy) return;
    if (pending.current?.text !== trimmed) pending.current = { text: trimmed, reqId: newRequestId() };
    setBusy(true); setMessage('');
    try {
      const result = await requestDraft(relayDeps, trimmed, pending.current.reqId, localToday(), Intl.DateTimeFormat().resolvedOptions().timeZone);
      setReply(result.reply);
      setDraft(result.trip);
      if (!result.trip) setMessage(result.reply || '초안을 만들지 못했어요. 장소와 기간을 넣어 다시 적어 주세요.');
    } catch (error) {
      setMessage(RELAY_MESSAGE[error instanceof RelayFailure ? error.reason : 'unavailable']);
    } finally { setBusy(false); }
  };

  const save = async () => {
    if (!draft || busy) return;
    setBusy(true); setMessage('');
    try {
      await localStore().saveTrip(draft);
      pending.current = null;
      navigate(`/trips/${encodeURIComponent(draft.tripId)}`, { replace: true });
    } catch { setMessage('일정을 저장하지 못했어요. 다시 시도해 주세요.'); }
    finally { setBusy(false); }
  };

  if (draft) {
    return (
      <main>
        <div className="row"><h1>{draft.title}</h1><span className="badge draft">초안</span></div>
        <p className="sub">{draft.startDate} ~ {draft.endDate}</p>
        {reply && <p className="notice">{reply}</p>}
        <TripTimeline trip={draft} />
        <div className="stack">
          {message && <p className="notice">{message}</p>}
          <Button onClick={save} disabled={busy}>이 일정 저장하기</Button>
          <button className="link" disabled={busy} onClick={() => { setDraft(null); setReply(''); setMessage(''); }}>다시 적기</button>
        </div>
      </main>
    );
  }
  return (
    <main>
      <h1>어떤 여행을 가고 싶나요?</h1>
      <p className="sub">장소와 기간, 하고 싶은 것을 한 문장으로 적어 주세요.</p>
      <div className="stack">
        <textarea className="field" value={text} maxLength={DRAFT_TEXT_LIMIT} placeholder="예) 도쿄 3박 4일, 야경이랑 라멘 중심"
          onChange={(e) => setText(e.target.value)} />
        {message && <p className="notice">{message}</p>}
        <Button onClick={ask} disabled={busy || !text.trim()}>{busy ? '초안을 만드는 중…' : '초안 만들기'}</Button>
        <p className="sub">AI가 만든 초안이라 틀릴 수 있어요. 저장 전에 확인해 주세요.</p>
      </div>
    </main>
  );
}
