import { IDBFactory, IDBObjectStore } from 'fake-indexeddb';
import { describe, expect, it, vi } from 'vitest';
import { indexedStore, memoryStore, type LocalStore } from '../src/store/local';
import type { Trip } from '../src/lib/trip';

const trip = (id: string): Trip => ({ format: 'bokki-trip', version: 1, tripId: id, title: '가짜 여행', startDate: '2026-12-10', endDate: '2026-12-11', items: [{ id: 'a', type: 'other', title: '산책', start: '2026-12-10' }] });

async function exercise(open: () => LocalStore) {
  const store = open();
  await store.saveTrip(trip('t1'));
  await store.saveTrip(trip('t2'));
  await store.saveExpense({ id: 'e1', tripId: 't1', date: '2026-12-10', amount: 1000, category: 'food', memo: '' });
  await store.saveExpense({ id: 'e2', tripId: 't2', date: '2026-12-10', amount: 2000, category: 'food', memo: '' });
  await store.saveSettings('t1', { budget: 5000, people: 2 });
  return store;
}

describe('이 기기 저장소', () => {
  it('IndexedDB: 다시 열어도 여행·지출·설정이 남고, 여행별로 나뉜다', async () => {
    const factory = new IDBFactory();
    await exercise(() => indexedStore(factory));
    const again = indexedStore(factory); // 새로고침·재진입
    expect((await again.trips()).map((t) => t.tripId).sort()).toEqual(['t1', 't2']);
    expect((await again.expenses('t1')).map((e) => e.id)).toEqual(['e1']);
    expect(await again.settings('t1')).toEqual({ budget: 5000, people: 2 });
    expect(await again.settings('t2')).toEqual({ budget: 0, people: 1 });
    await again.deleteTrip('t1');
    expect(await again.trip('t1')).toBeNull();
    expect(await again.expenses('t1')).toEqual([]);
    expect(await again.settings('t1')).toEqual({ budget: 0, people: 1 });
    expect((await again.expenses('t2')).map((e) => e.id)).toEqual(['e2']);
  });
  it('개별 요청 성공 뒤 트랜잭션이 취소되면 저장·삭제 성공으로 처리하지 않는다', async () => {
    const store = await exercise(() => indexedStore(new IDBFactory()));
    const originalPut = IDBObjectStore.prototype.put;
    const put = vi.spyOn(IDBObjectStore.prototype, 'put').mockImplementationOnce(function (this: IDBObjectStore, ...args) {
      const request = originalPut.apply(this, args);
      request.addEventListener('success', () => this.transaction.abort());
      return request;
    });
    try {
      await expect(store.saveTrip(trip('t3'))).rejects.toBeTruthy();
      expect(await store.trip('t3')).toBeNull();
    } finally { put.mockRestore(); }

    const originalDelete = IDBObjectStore.prototype.delete;
    const remove = vi.spyOn(IDBObjectStore.prototype, 'delete').mockImplementationOnce(function (this: IDBObjectStore, ...args) {
      const request = originalDelete.apply(this, args);
      request.addEventListener('success', () => this.transaction.abort());
      return request;
    });
    try {
      await expect(store.deleteTrip('t1')).rejects.toBeTruthy();
      expect(await store.trip('t1')).toEqual(trip('t1'));
      expect((await store.expenses('t1')).map(expense => expense.id)).toEqual(['e1']);
      expect(await store.settings('t1')).toEqual({ budget: 5000, people: 2 });
    } finally { remove.mockRestore(); }
  });
  it('메모리 대체 저장소도 같은 동작이고, 유지되지 않음을 알린다', async () => {
    const store = await exercise(memoryStore);
    expect(store.persistent).toBe(false);
    expect((await store.expenses('t2')).map((e) => e.id)).toEqual(['e2']);
    await store.deleteTrip('t2');
    expect(await store.expenses('t2')).toEqual([]);
  });
});
