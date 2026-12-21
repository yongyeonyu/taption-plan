import { Button } from '@toss/tds-mobile';
import { useCallback, useEffect, useState } from 'react';
import { useParams } from 'react-router-dom';
import { newId } from '../lib/id';
import { CATEGORIES, CATEGORY_LABEL, fromCsv, readExpense, summarize, toCsv, won, type Expense, type LedgerSettings } from '../lib/ledger';
import { localToday } from '../lib/trip';
import { saveCsv } from '../sdk';
import { localStore } from '../store/local';

const digits = (value: string) => Number(value.replace(/\D/g, '')) || 0;

/** S3 여행 가계부. 이 기기에만 저장한다(서버로 보내지 않는다). */
export function Ledger() {
  const { tripId = '' } = useParams();
  const store = localStore();
  const [expenses, setExpenses] = useState<Expense[]>([]);
  const [settings, setSettings] = useState<LedgerSettings>({ budget: 0, people: 1 });
  const [form, setForm] = useState({ amount: '', category: 'food', memo: '', date: localToday() });
  const [message, setMessage] = useState('');

  const load = useCallback(async () => {
    setExpenses(await store.expenses(tripId));
    setSettings(await store.settings(tripId));
  }, [store, tripId]);
  useEffect(() => { load().catch(() => setMessage('저장된 내역을 읽지 못했어요.')); }, [load]);

  const add = async () => {
    const found = readExpense(tripId, form, newId('exp'));
    if ('error' in found) { setMessage(found.error === 'bad_amount' ? '금액을 숫자로 적어 주세요.' : '날짜를 확인해 주세요.'); return; }
    try { await store.saveExpense(found); }
    catch { setMessage('지출을 저장하지 못했어요. 다시 시도해 주세요.'); return; }
    setForm({ ...form, amount: '', memo: '' });
    setMessage('');
    await load();
  };
  const change = async (next: LedgerSettings) => {
    setSettings(next);
    try { await store.saveSettings(tripId, next); }
    catch { setMessage('예산·인원 설정을 저장하지 못했어요.'); }
  };
  const sum = summarize(expenses, settings);
  const used = sum.budget ? Math.min(100, Math.round((sum.total / sum.budget) * 100)) : 0;

  return (
    <main>
      <h1>여행 가계부</h1>
      <p className="sub">{store.persistent ? '이 기기에 저장됩니다. 기기를 바꾸면 CSV로 옮겨 주세요.' : '이 기기에서는 저장이 유지되지 않아요. CSV로 내보내 주세요.'}</p>

      <div className="card">
        <p className="sub">쓴 돈</p>
        <p className="total">{won(sum.total)}</p>
        {sum.remaining !== null && (
          <>
            <p className="sub">예산 {won(sum.budget)} 중 {sum.remaining >= 0 ? `${won(sum.remaining)} 남음` : `${won(-sum.remaining)} 넘음`}</p>
            <div className="bar"><span style={{ width: `${used}%` }} /></div>
          </>
        )}
        {sum.people > 1 && <p className="sub">{sum.people}명이 나누면 한 사람 {won(sum.perPerson)}</p>}
      </div>

      <div className="grid2">
        <input className="field" inputMode="numeric" placeholder="예산(원)" value={settings.budget ? settings.budget.toLocaleString('ko-KR') : ''}
          onChange={(e) => change({ ...settings, budget: digits(e.target.value) })} />
        <input className="field" inputMode="numeric" placeholder="인원" value={settings.people > 1 ? String(settings.people) : ''}
          onChange={(e) => change({ ...settings, people: Math.max(1, Math.min(99, digits(e.target.value))) })} />
      </div>

      <h2>지출 적기</h2>
      <div className="stack">
        <div className="grid2">
          <input className="field" inputMode="numeric" placeholder="금액(원)" value={form.amount} onChange={(e) => setForm({ ...form, amount: e.target.value })} />
          <select className="field" value={form.category} onChange={(e) => setForm({ ...form, category: e.target.value })}>
            {CATEGORIES.map((c) => <option key={c} value={c}>{CATEGORY_LABEL[c]}</option>)}
          </select>
        </div>
        <div className="grid2">
          <input className="field" type="date" value={form.date} onChange={(e) => setForm({ ...form, date: e.target.value })} />
          <input className="field" placeholder="메모" maxLength={100} value={form.memo} onChange={(e) => setForm({ ...form, memo: e.target.value })} />
        </div>
        {message && <p className="notice">{message}</p>}
        <Button onClick={add}>적기</Button>
      </div>

      {sum.byCategory.length > 0 && (
        <>
          <h2>분류별</h2>
          <div className="card">{sum.byCategory.map((c) => <div className="row" key={c.category}><span>{CATEGORY_LABEL[c.category]}</span><strong>{won(c.total)}</strong></div>)}</div>
          <h2>날짜별</h2>
          {sum.byDay.map(({ day, total }) => (
            <div className="card" key={day}>
              <div className="row"><strong>{day}</strong><strong>{won(total)}</strong></div>
              {expenses.filter((e) => e.date === day).map((e) => (
                <div className="row" key={e.id}>
                  <span className="sub">{CATEGORY_LABEL[e.category]}{e.memo ? ` · ${e.memo}` : ''}</span>
                  <span>{won(e.amount)} <button className="link" onClick={async () => { await store.deleteExpense(e.id); await load(); }}>지우기</button></span>
                </div>
              ))}
            </div>
          ))}
          <div className="stack">
            <Button onClick={async () => { if (!(await saveCsv(`trip-ledger-${localToday()}.csv`, toCsv(expenses)))) setMessage('내보내지 못했어요.'); }}>CSV로 내보내기</Button>
          </div>
        </>
      )}
      <div className="stack">
        <label className="link">CSV에서 가져오기
          <input type="file" accept=".csv,text/csv" hidden onChange={async (e) => {
            const file = e.target.files?.[0];
            e.target.value = '';
            if (!file) return;
            const read = fromCsv(await file.text(), tripId, () => newId('exp'));
            for (const item of read.expenses) await store.saveExpense(item);
            setMessage(`${read.expenses.length}건을 가져왔어요.${read.skipped ? ` 읽지 못한 줄 ${read.skipped}개.` : ''}`);
            await load();
          }} />
        </label>
      </div>
    </main>
  );
}
