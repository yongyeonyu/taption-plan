// 여행 가계부(1안: 이 기기에만 저장). 금액은 원 단위 정수. 카드번호·좌표는 받지 않는다.
export const CATEGORIES = ['food', 'lodging', 'transport', 'sightseeing', 'shopping', 'other'] as const;
export type Category = (typeof CATEGORIES)[number];
export const CATEGORY_LABEL: Record<Category, string> = { food: '식비', lodging: '숙박', transport: '교통', sightseeing: '관광', shopping: '쇼핑', other: '기타' };

export interface Expense {
  id: string;
  tripId: string;
  date: string; // YYYY-MM-DD
  amount: number; // 원
  category: Category;
  memo: string;
}
export interface LedgerSettings { budget: number; people: number }

const DATE = /^\d{4}-\d{2}-\d{2}$/;
// 13~19자리 숫자(사이에 공백·하이픈 허용)는 카드번호일 수 있어 메모에 남기지 않는다.
const CARD_LIKE = /(?:\d[ -]?){13,19}/g;
export const scrubMemo = (memo: string) => memo.replace(CARD_LIKE, '').replace(/\s+/g, ' ').trim().slice(0, 100);

export type ExpenseInput = { date: string; amount: string | number; category: string; memo?: string };
/** 입력 확인. 틀리면 { error }. */
export function readExpense(tripId: string, input: ExpenseInput, id: string): Expense | { error: 'bad_amount' | 'bad_date' } {
  const amount = typeof input.amount === 'number' ? input.amount : Number(String(input.amount).replace(/[,\s원]/g, ''));
  if (!Number.isInteger(amount) || amount <= 0 || amount > 1_000_000_000) return { error: 'bad_amount' };
  if (!DATE.test(input.date)) return { error: 'bad_date' };
  const date = new Date(`${input.date}T00:00:00Z`);
  if (Number.isNaN(date.getTime()) || date.toISOString().slice(0, 10) !== input.date) return { error: 'bad_date' };
  const category = (CATEGORIES as readonly string[]).includes(input.category) ? (input.category as Category) : 'other';
  return { id, tripId, date: input.date, amount, category, memo: scrubMemo(input.memo ?? '') };
}

export interface Summary {
  total: number;
  byDay: { day: string; total: number }[];
  byCategory: { category: Category; total: number }[];
  budget: number;
  remaining: number | null; // 예산이 없으면 null
  perPerson: number; // N빵: 올림(모자라지 않게)
  people: number;
}
export function summarize(expenses: Expense[], settings: LedgerSettings): Summary {
  const days = new Map<string, number>(), cats = new Map<Category, number>();
  let total = 0;
  for (const e of expenses) {
    total += e.amount;
    days.set(e.date, (days.get(e.date) ?? 0) + e.amount);
    cats.set(e.category, (cats.get(e.category) ?? 0) + e.amount);
  }
  const people = Number.isInteger(settings.people) && settings.people >= 1 ? Math.min(settings.people, 99) : 1;
  const budget = Number.isInteger(settings.budget) && settings.budget > 0 ? settings.budget : 0;
  return {
    total,
    byDay: [...days.entries()].sort(([a], [b]) => a.localeCompare(b)).map(([day, t]) => ({ day, total: t })),
    byCategory: CATEGORIES.filter((c) => cats.has(c)).map((category) => ({ category, total: cats.get(category)! })),
    budget, remaining: budget ? budget - total : null, perPerson: Math.ceil(total / people), people,
  };
}

const cell = (value: string | number) => {
  let text = String(value);
  if (/^[=+\-@'\t\r]/.test(text)) text = `'${text}`; // 표 프로그램이 수식으로 읽지 않게
  return /[",\n\r]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
};
/** CSV 내보내기(엑셀이 한글을 읽도록 BOM을 붙인다). */
export function toCsv(expenses: Expense[]): string {
  const rows = [...expenses].sort((a, b) => a.date.localeCompare(b.date) || a.id.localeCompare(b.id))
    .map((e) => [e.date, e.amount, CATEGORY_LABEL[e.category], e.memo].map(cell).join(','));
  return `﻿${['날짜,금액,분류,메모', ...rows].join('\r\n')}\r\n`;
}

/** CSV 가져오기(이 앱이 내보낸 모양). 읽지 못한 줄 수를 함께 돌려준다. */
export function fromCsv(text: string, tripId: string, newId: () => string): { expenses: Expense[]; skipped: number } {
  const label = new Map(Object.entries(CATEGORY_LABEL).map(([k, v]) => [v, k as Category]));
  const lines = text.replace(/^﻿/, '').split(/\r?\n/);
  const expenses: Expense[] = [];
  let skipped = 0;
  let header = true;
  for (const line of lines) {
    if (!line.trim()) continue;
    if (header) { header = false; continue; }
    const cols = parseLine(line);
    const found = readExpense(tripId, { date: cols[0] ?? '', amount: cols[1] ?? '', category: label.get(cols[2] ?? '') ?? 'other', memo: (cols[3] ?? '').replace(/^'/, '') }, newId());
    if ('error' in found) skipped++; else expenses.push(found);
  }
  return { expenses, skipped };
}
function parseLine(line: string): string[] {
  const out: string[] = [];
  let cur = '', quoted = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (quoted) {
      if (ch === '"' && line[i + 1] === '"') { cur += '"'; i++; } else if (ch === '"') quoted = false; else cur += ch;
    } else if (ch === '"') quoted = true;
    else if (ch === ',') { out.push(cur); cur = ''; } else cur += ch;
  }
  return [...out, cur];
}

export const won = (n: number) => `${n.toLocaleString('ko-KR')}원`;
