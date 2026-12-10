import { createClient, type SupabaseClient } from "@supabase/supabase-js";

const supabaseUrl =
  process.env.NEXT_PUBLIC_SUPABASE_URL?.trim() ||
  "https://dudxikzfszckgoxcbbhh.supabase.co";
const supabaseAnonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY?.trim() || "";

/**
 * Shared browser/SSR Supabase client.
 * Returns null when NEXT_PUBLIC_SUPABASE_ANON_KEY is not configured so static
 * Next.js prerendering succeeds without throwing at module evaluation time.
 */
export const supabase: SupabaseClient | null =
  supabaseUrl && supabaseAnonKey
    ? createClient(supabaseUrl, supabaseAnonKey, {
        realtime: {
          params: {
            eventsPerSecond: 10,
          },
        },
      })
    : null;

export function isSupabaseConfigured(): boolean {
  return Boolean(supabase);
}

export function getSupabaseUrl(): string {
  return supabaseUrl;
}
