import { createChunkedStorage, type KeyValueStore } from '../chunkedStorage';

function memoryStore(): KeyValueStore & { data: Map<string, string> } {
  const data = new Map<string, string>();
  return {
    data,
    getItemAsync: async (k) => data.get(k) ?? null,
    setItemAsync: async (k, v) => {
      data.set(k, v);
    },
    deleteItemAsync: async (k) => {
      data.delete(k);
    },
  };
}

describe('createChunkedStorage', () => {
  it('round-trips a value larger than one chunk', async () => {
    const store = memoryStore();
    const storage = createChunkedStorage(store, 10);
    const value = 'x'.repeat(95);
    await storage.setItem('sb-auth-token', value);
    expect(await storage.getItem('sb-auth-token')).toBe(value);
    expect(store.data.size).toBe(11); // 10 chunks + count
  });

  it('returns null for a missing key', async () => {
    const storage = createChunkedStorage(memoryStore());
    expect(await storage.getItem('nothing')).toBeNull();
  });

  it('removes every chunk', async () => {
    const store = memoryStore();
    const storage = createChunkedStorage(store, 4);
    await storage.setItem('k', 'abcdefghij');
    await storage.removeItem('k');
    expect(store.data.size).toBe(0);
  });

  it('clears old chunks when a shorter value is written', async () => {
    const store = memoryStore();
    const storage = createChunkedStorage(store, 4);
    await storage.setItem('k', 'abcdefghij');
    await storage.setItem('k', 'ab');
    expect(await storage.getItem('k')).toBe('ab');
    expect(store.data.size).toBe(2);
  });

  it('treats a missing chunk as no value', async () => {
    const store = memoryStore();
    const storage = createChunkedStorage(store, 4);
    await storage.setItem('k', 'abcdefghij');
    store.data.delete('k.1');
    expect(await storage.getItem('k')).toBeNull();
  });

  it('sanitizes keys the secure store would reject', async () => {
    const store = memoryStore();
    const storage = createChunkedStorage(store);
    await storage.setItem('sb:abc/auth token', 'v');
    expect([...store.data.keys()].every((k) => /^[A-Za-z0-9._-]+$/.test(k))).toBe(true);
  });
});
