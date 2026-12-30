import { createClient, type Session, type User } from '@supabase/supabase-js';
import type { Contributor } from '../types';

const DEFAULT_SUPABASE_URL = 'https://ynyyusjtacnhfumknrmu.supabase.co';
const DEFAULT_SUPABASE_PUBLISHABLE_KEY =
  'sb_publishable_tTEepjmMiSHeDgLfiMTxlg_SK6DTiO9';

const supabaseUrl =
  import.meta.env.VITE_SUPABASE_URL || DEFAULT_SUPABASE_URL;
const supabasePublishableKey =
  import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY || DEFAULT_SUPABASE_PUBLISHABLE_KEY;

export const supabase = createClient(supabaseUrl, supabasePublishableKey, {
  auth: {
    flowType: 'pkce',
    detectSessionInUrl: true,
    persistSession: true,
    autoRefreshToken: true,
  },
});

export function extractGithubLoginFromUser(user: Pick<User, 'identities' | 'user_metadata'> | null): string | null {
  if (!user) return null;

  const ghIdentity = user.identities?.find((i) => i.provider === 'github');
  const rawFromIdentity =
    ghIdentity?.identity_data?.user_name ??
    ghIdentity?.identity_data?.preferred_username;
  const rawFromMeta =
    user.user_metadata?.user_name ??
    user.user_metadata?.preferred_username;

  const candidate = rawFromIdentity ?? rawFromMeta;
  if (typeof candidate !== 'string' || !candidate.trim()) return null;
  return candidate.trim();
}

export function matchContributorForGithubLogin(
  login: string | null,
  contributors: Contributor[]
): Contributor | null {
  if (!login) return null;
  const target = login.trim().toLowerCase();
  return (
    contributors.find(
      (c) =>
        (c.github && c.github.toLowerCase() === target) ||
        c.id.toLowerCase() === target
    ) ?? null
  );
}

export async function signInWithGithub(): Promise<{ error: Error | null }> {
  const redirectTo = `${window.location.origin}${window.location.pathname}`;
  const { error } = await supabase.auth.signInWithOAuth({
    provider: 'github',
    options: {
      redirectTo,
    },
  });
  return { error: error ? new Error(error.message) : null };
}

export async function signOutGithub(): Promise<void> {
  await supabase.auth.signOut();
}

export async function syncAuthenticatedProfile(session: Session | null): Promise<void> {
  const user = session?.user;
  if (!user) return;
  const login = extractGithubLoginFromUser(user);
  if (!login) return;

  const avatarUrl =
    typeof user.user_metadata?.avatar_url === 'string'
      ? user.user_metadata.avatar_url
      : null;

  await supabase.from('player_profiles').upsert(
    {
      id: user.id,
      github_username: login,
      avatar_url: avatarUrl,
      last_seen_at: new Date().toISOString(),
      updated_at: new Date().toISOString(),
    },
    { onConflict: 'id' }
  );
}
