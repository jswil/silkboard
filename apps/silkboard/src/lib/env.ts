/**
 * Public, build-time configuration. Only values prefixed EXPO_PUBLIC_ are
 * bundled into the app, and anything bundled is visible to users, so never
 * put secrets here. The Supabase publishable key is designed to be public:
 * row-level security in the database is what protects data.
 */

export type AppEnv = {
  supabaseUrl: string;
  supabaseKey: string;
};

export function readEnv(source: Record<string, string | undefined>): AppEnv | null {
  const supabaseUrl = source.EXPO_PUBLIC_SUPABASE_URL?.trim();
  const supabaseKey = source.EXPO_PUBLIC_SUPABASE_KEY?.trim();
  if (!supabaseUrl || !supabaseKey) return null;

  let url: URL;
  try {
    url = new URL(supabaseUrl);
  } catch {
    throw new Error('EXPO_PUBLIC_SUPABASE_URL is not a valid URL.');
  }
  const isLocal = url.hostname === 'localhost' || url.hostname === '127.0.0.1';
  if (url.protocol !== 'https:' && !isLocal) {
    throw new Error('EXPO_PUBLIC_SUPABASE_URL must use https.');
  }
  if (supabaseKey.startsWith('sb_secret_') || /service_role/.test(supabaseKey)) {
    throw new Error('A secret Supabase key was bundled into the app. Use the publishable key.');
  }
  return { supabaseUrl: url.origin, supabaseKey };
}

export const env = readEnv({
  EXPO_PUBLIC_SUPABASE_URL: process.env.EXPO_PUBLIC_SUPABASE_URL,
  EXPO_PUBLIC_SUPABASE_KEY: process.env.EXPO_PUBLIC_SUPABASE_KEY,
});
