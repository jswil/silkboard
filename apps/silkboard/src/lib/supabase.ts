import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import * as SecureStore from 'expo-secure-store';
import { Platform } from 'react-native';

import { createChunkedStorage } from './chunkedStorage';
import { env } from './env';

/**
 * Native: session tokens go to the Keychain / Keystore.
 * Web: supabase-js uses browser storage; the strict Content-Security-Policy
 * in public/_headers is the main defense against token theft via XSS.
 */
const nativeStorage = createChunkedStorage({
  getItemAsync: (k) => SecureStore.getItemAsync(k),
  setItemAsync: (k, v) =>
    SecureStore.setItemAsync(k, v, {
      keychainAccessible: SecureStore.AFTER_FIRST_UNLOCK_THIS_DEVICE_ONLY,
    }),
  deleteItemAsync: (k) => SecureStore.deleteItemAsync(k),
});

export const supabase: SupabaseClient | null = env
  ? createClient(env.supabaseUrl, env.supabaseKey, {
      auth: {
        storage: Platform.OS === 'web' ? undefined : nativeStorage,
        autoRefreshToken: true,
        persistSession: true,
        detectSessionInUrl: Platform.OS === 'web',
        flowType: 'pkce',
      },
    })
  : null;
