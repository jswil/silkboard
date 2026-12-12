/**
 * Stores values larger than the secure store's per-item limit by splitting
 * them into chunks. On iOS the chunks live in the Keychain and on Android in
 * the Keystore-backed encrypted store, so session tokens never touch plain
 * device storage.
 */

export interface KeyValueStore {
  getItemAsync(key: string): Promise<string | null>;
  setItemAsync(key: string, value: string): Promise<void>;
  deleteItemAsync(key: string): Promise<void>;
}

/** expo-secure-store warns above 2048 bytes; stay well under it. */
export const CHUNK_SIZE = 1800;

/** Secure store keys may only contain letters, digits, ".", "-" and "_". */
function safeKey(key: string): string {
  return key.replace(/[^A-Za-z0-9._-]/g, '_');
}

export function createChunkedStorage(store: KeyValueStore, chunkSize = CHUNK_SIZE) {
  const countKey = (key: string) => `${safeKey(key)}.n`;
  const chunkKey = (key: string, i: number) => `${safeKey(key)}.${i}`;

  async function removeItem(key: string): Promise<void> {
    const raw = await store.getItemAsync(countKey(key));
    const count = raw ? Number.parseInt(raw, 10) : 0;
    await Promise.all(
      Array.from({ length: Number.isFinite(count) ? count : 0 }, (_, i) =>
        store.deleteItemAsync(chunkKey(key, i)),
      ),
    );
    await store.deleteItemAsync(countKey(key));
  }

  return {
    async getItem(key: string): Promise<string | null> {
      const raw = await store.getItemAsync(countKey(key));
      if (raw === null) return null;
      const count = Number.parseInt(raw, 10);
      if (!Number.isFinite(count) || count < 0) return null;
      const parts = await Promise.all(
        Array.from({ length: count }, (_, i) => store.getItemAsync(chunkKey(key, i))),
      );
      // A missing chunk means the value is corrupt; treat it as signed out.
      if (parts.some((p) => p === null)) return null;
      return parts.join('');
    },

    async setItem(key: string, value: string): Promise<void> {
      await removeItem(key);
      const count = Math.ceil(value.length / chunkSize);
      for (let i = 0; i < count; i++) {
        await store.setItemAsync(chunkKey(key, i), value.slice(i * chunkSize, (i + 1) * chunkSize));
      }
      // Write the count last so a partial write is never read as complete.
      await store.setItemAsync(countKey(key), String(count));
    },

    removeItem,
  };
}
