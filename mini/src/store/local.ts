// 이 기기 저장소. 정본은 IndexedDB이고, 쓸 수 없는 환경(사생활 보호 모드 등)에서는 메모리로 버틴다.
import type { Expense, LedgerSettings } from '../lib/ledger';
import type { Trip } from '../lib/trip';

const DB = 'bokki-plan-mini', VERSION = 1;
type StoreName = 'trips' | 'expenses' | 'settings';

function open(factory: IDBFactory): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const request = factory.open(DB, VERSION);
    request.onupgradeneeded = () => {
      const db = request.result;
      db.createObjectStore('trips', { keyPath: 'tripId' });
      db.createObjectStore('expenses', { keyPath: 'id' }).createIndex('tripId', 'tripId');
      db.createObjectStore('settings', { keyPath: 'tripId' });
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}
const done = <T>(request: IDBRequest<T>) => new Promise<T>((resolve, reject) => {
  request.onsuccess = () => resolve(request.result);
  request.onerror = () => reject(request.error);
});

export interface LocalStore {
  trips(): Promise<Trip[]>;
  trip(tripId: string): Promise<Trip | null>;
  saveTrip(trip: Trip): Promise<void>;
  deleteTrip(tripId: string): Promise<void>;
  expenses(tripId: string): Promise<Expense[]>;
  saveExpense(expense: Expense): Promise<void>;
  deleteExpense(id: string): Promise<void>;
  settings(tripId: string): Promise<LedgerSettings>;
  saveSettings(tripId: string, settings: LedgerSettings): Promise<void>;
  persistent: boolean; // false면 메모리뿐(화면에 알린다)
}

const DEFAULT_SETTINGS: LedgerSettings = { budget: 0, people: 1 };

export function indexedStore(factory: IDBFactory): LocalStore {
  let db: Promise<IDBDatabase> | null = null;
  const tx = async (name: StoreName, mode: IDBTransactionMode) => ((db ??= open(factory)), (await db).transaction(name, mode).objectStore(name));
  return {
    persistent: true,
    trips: async () => done((await tx('trips', 'readonly')).getAll() as IDBRequest<Trip[]>),
    trip: async (id) => (await done((await tx('trips', 'readonly')).get(id) as IDBRequest<Trip | undefined>)) ?? null,
    saveTrip: async (trip) => { await done((await tx('trips', 'readwrite')).put(trip)); },
    async deleteTrip(id) {
      await done((await tx('trips', 'readwrite')).delete(id));
      for (const e of await this.expenses(id)) await this.deleteExpense(e.id);
      await done((await tx('settings', 'readwrite')).delete(id));
    },
    expenses: async (tripId) => done((await tx('expenses', 'readonly')).index('tripId').getAll(tripId) as IDBRequest<Expense[]>),
    saveExpense: async (expense) => { await done((await tx('expenses', 'readwrite')).put(expense)); },
    deleteExpense: async (id) => { await done((await tx('expenses', 'readwrite')).delete(id)); },
    async settings(tripId) {
      const row = await done((await tx('settings', 'readonly')).get(tripId) as IDBRequest<(LedgerSettings & { tripId: string }) | undefined>);
      return row ? { budget: row.budget, people: row.people } : { ...DEFAULT_SETTINGS };
    },
    saveSettings: async (tripId, settings) => { await done((await tx('settings', 'readwrite')).put({ tripId, ...settings })); },
  };
}

export function memoryStore(): LocalStore {
  const trips = new Map<string, Trip>(), expenses = new Map<string, Expense>(), settings = new Map<string, LedgerSettings>();
  return {
    persistent: false,
    trips: async () => [...trips.values()],
    trip: async (id) => trips.get(id) ?? null,
    saveTrip: async (trip) => { trips.set(trip.tripId, trip); },
    deleteTrip: async (id) => { trips.delete(id); settings.delete(id); for (const [k, e] of expenses) if (e.tripId === id) expenses.delete(k); },
    expenses: async (tripId) => [...expenses.values()].filter((e) => e.tripId === tripId),
    saveExpense: async (e) => { expenses.set(e.id, e); },
    deleteExpense: async (id) => { expenses.delete(id); },
    settings: async (tripId) => settings.get(tripId) ?? { ...DEFAULT_SETTINGS },
    saveSettings: async (tripId, s) => { settings.set(tripId, s); },
  };
}

let shared: LocalStore | null = null;
export function localStore(): LocalStore {
  if (!shared) {
    try { shared = typeof indexedDB !== 'undefined' ? indexedStore(indexedDB) : memoryStore(); } catch { shared = memoryStore(); }
  }
  return shared;
}
