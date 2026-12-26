import { describe, expect, it } from 'vitest';
import { fromCsv, readExpense, scrubMemo, summarize, toCsv, type Expense } from '../src/lib/ledger';

const e = (id: string, date: string, amount: number, category: Expense['category'] = 'food', memo = ''): Expense => ({ id, tripId: 't1', date, amount, category, memo });

describe('여행 가계부', () => {
  it('입력 확인: 금액은 양의 정수, 날짜는 YYYY-MM-DD, 모르는 분류는 기타', () => {
    expect(readExpense('t1', { date: '2026-12-10', amount: '12,000원', category: 'food', memo: ' 라멘 ' }, 'a')).toEqual(e('a', '2026-12-10', 12000, 'food', '라멘'));
    expect(readExpense('t1', { date: '2026-12-10', amount: '0', category: 'food' }, 'a')).toEqual({ error: 'bad_amount' });
    expect(readExpense('t1', { date: '2026-12-10', amount: '1.5', category: 'food' }, 'a')).toEqual({ error: 'bad_amount' });
    expect(readExpense('t1', { date: '12/10', amount: '100', category: 'food' }, 'a')).toEqual({ error: 'bad_date' });
    expect(readExpense('t1', { date: '2026-12-10', amount: 100, category: '???' }, 'a')).toMatchObject({ category: 'other' });
  });
  it('메모에 카드번호 모양이 있으면 지운다', () => {
    expect(scrubMemo('택시 1234-5678-9012-3456 결제')).toBe('택시 결제');
    expect(scrubMemo('입장권 2장 15000')).toBe('입장권 2장 15000');
  });
  it('합계: 날짜별·분류별, 예산 잔액, N빵은 올림', () => {
    const list = [e('a', '2026-12-11', 10000, 'food'), e('b', '2026-12-10', 5000, 'transport'), e('c', '2026-12-11', 5001, 'food')];
    const sum = summarize(list, { budget: 30000, people: 3 });
    expect(sum.total).toBe(20001);
    expect(sum.byDay).toEqual([{ day: '2026-12-10', total: 5000 }, { day: '2026-12-11', total: 15001 }]);
    expect(sum.byCategory).toEqual([{ category: 'food', total: 15001 }, { category: 'transport', total: 5000 }]);
    expect(sum.remaining).toBe(9999);
    expect(sum.perPerson).toBe(6667);
    expect(summarize(list, { budget: 0, people: 0 })).toMatchObject({ remaining: null, people: 1, perPerson: 20001 });
  });
  it('CSV에서 잘못된 날짜를 건너뛰고 윤일과 메모 앞의 작은따옴표를 보존한다', () => {
    const rows = [e('a', '2026-02-29', 1), e('b', '2028-02-29', 2, 'food', "'정산"), e('c', '2028-04-31', 3)];
    const back = fromCsv('\n' + toCsv(rows), 't1', () => 'b');
    expect(back.skipped).toBe(2);
    expect(back.expenses).toEqual([rows[1]]);
  });
  it('CSV: 내보낸 것을 그대로 다시 읽고, 수식처럼 보이는 메모는 막는다', () => {
    const list = [e('b', '2026-12-11', 7000, 'food', '라멘, "특"'), e('a', '2026-12-10', 3000, 'other', '=SUM(A1)')];
    const csv = toCsv(list);
    expect(csv.startsWith('﻿날짜,금액,분류,메모\r\n2026-12-10,3000,기타,\'=SUM(A1)\r\n')).toBe(true);
    let n = 0;
    const back = fromCsv(`${csv}엉터리 줄\r\n`, 't2', () => `n${++n}`);
    expect(back.skipped).toBe(1);
    expect(back.expenses).toEqual([
      { id: 'n1', tripId: 't2', date: '2026-12-10', amount: 3000, category: 'other', memo: '=SUM(A1)' },
      { id: 'n2', tripId: 't2', date: '2026-12-11', amount: 7000, category: 'food', memo: '라멘, "특"' },
    ]);
  });
});
