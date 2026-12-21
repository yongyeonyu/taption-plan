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

const committed = (transaction: IDBTransaction) => new Promise<void>((resolve, reject) => {
  transaction.oncomplete = () => resolve();
  transaction.onabort = () => reject(transaction.error ?? new Error('저장이 취소됐어요.'));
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
  const database = () => db ??= open(factory);
  const read = async (name: StoreName) => (await database()).transaction(name, 'readonly').objectStore(name);
  const write = async (name: StoreName, operation: (store: IDBObjectStore) => IDBRequest) => {
    const transaction = (await database()).transaction(name, 'readwrite');
    operation(transaction.objectStore(name));
    await committed(transaction);
  };
  return {
    persistent: true,
    trips: async () => done((await read('trips')).getAll() as IDBRequest<Trip[]>),
    trip: async (id) => (await done((await read('trips')).get(id) as IDBRequest<Trip | undefined>)) ?? null,
    saveTrip: (trip) => write('trips', store => store.put(trip)),
    async deleteTrip(id) {
      const transaction = (await database()).transaction(['trips', 'expenses', 'settings'], 'readwrite');
      const expenses = transaction.objectStore('expenses');
      const cursor = expenses.index('tripId').openKeyCursor(id);
      cursor.onsuccess = () => {
        const found = cursor.result;
        if (!found) return;
        expenses.delete(found.primaryKey);
        found.continue();
      };
      transaction.objectStore('trips').delete(id);
      transaction.objectStore('settings').delete(id);
      await committed(transaction);
    },
    expenses: async (tripId) => done((await read('expenses')).index('tripId').getAll(tripId) as IDBRequest<Expense[]>),
    saveExpense: (expense) => write('expenses', store => store.put(expense)),
    deleteExpense: (id) => write('expenses', store => store.delete(id)),
    async settings(tripId) {
      const row = await done((await read('settings')).get(tripId) as IDBRequest<(LedgerSettings & { tripId: string }) | undefined>);
      return row ? { budget: row.budget, people: row.people } : { ...DEFAULT_SETTINGS };
    },
    saveSettings: (tripId, settings) => write('settings', store => store.put({ tripId, ...settings })),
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
