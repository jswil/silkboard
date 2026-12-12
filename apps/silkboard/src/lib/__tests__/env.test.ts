import { readEnv } from '../env';

describe('readEnv', () => {
  it('returns null when not configured', () => {
    expect(readEnv({})).toBeNull();
  });

  it('accepts an https URL and publishable key', () => {
    expect(
      readEnv({
        EXPO_PUBLIC_SUPABASE_URL: 'https://abc.supabase.co/',
        EXPO_PUBLIC_SUPABASE_KEY: 'sb_publishable_123',
      }),
    ).toEqual({ supabaseUrl: 'https://abc.supabase.co', supabaseKey: 'sb_publishable_123' });
  });

  it('allows http only for local development', () => {
    expect(
      readEnv({
        EXPO_PUBLIC_SUPABASE_URL: 'http://127.0.0.1:54321',
        EXPO_PUBLIC_SUPABASE_KEY: 'k',
      }),
    ).not.toBeNull();
    expect(() =>
      readEnv({
        EXPO_PUBLIC_SUPABASE_URL: 'http://abc.supabase.co',
        EXPO_PUBLIC_SUPABASE_KEY: 'k',
      }),
    ).toThrow(/https/);
  });

  it('refuses a secret key in the client bundle', () => {
    expect(() =>
      readEnv({
        EXPO_PUBLIC_SUPABASE_URL: 'https://abc.supabase.co',
        EXPO_PUBLIC_SUPABASE_KEY: 'sb_secret_abc',
      }),
    ).toThrow(/secret/);
  });
});
