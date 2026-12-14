/**
 * Centralised auth/session storage helpers.
 *
 * A logout must be *complete*: in-memory state, localStorage, sessionStorage
 * and cookies. Every key the portal writes for session purposes is matched by
 * the patterns below, so `purgeAuthStorage()` can never leave a stale session
 * (or a demo user) behind.
 */

export const SESSION_KEY = "kc_portal_session";
export const INTENDED_PATH_KEY = "kc_intended_path";
export const LOGGED_OUT_KEY = "kc_logged_out";

/**
 * A storage/cookie key is treated as session state when it contains any of
 * these fragments. Deliberately fragment-based so vendor keys (e.g. Supabase
 * `sb-<ref>-auth-token`) are swept too.
 *
 * Note: `kc_portal_locale` intentionally does NOT match, so the user's
 * language preference survives a logout.
 */
const SESSION_KEY_PATTERNS = ["session", "token", "auth", "supabase", "sb-"];

function isSessionKey(key: string): boolean {
  const lower = key.toLowerCase();
  if (lower === LOGGED_OUT_KEY) return false;
  return SESSION_KEY_PATTERNS.some((pattern) => lower.includes(pattern));
}

function isStorageAvailable(store: Storage | undefined): store is Storage {
  if (!store) return false;
  try {
    const probe = "__kc_probe__";
    store.setItem(probe, "1");
    store.removeItem(probe);
    return true;
  } catch {
    // Safari private mode / blocked storage
    return false;
  }
}

function purgeStore(store: Storage | undefined): void {
  if (!isStorageAvailable(store)) return;
  const doomed: string[] = [];
  for (let i = 0; i < store.length; i += 1) {
    const key = store.key(i);
    if (key && isSessionKey(key)) doomed.push(key);
  }
  doomed.forEach((key) => {
    try {
      store.removeItem(key);
    } catch {
      /* ignore */
    }
  });
}

function expireCookie(name: string): void {
  const hostname = window.location.hostname;
  // Host-only cookie plus the common domain variants.
  const domains = ["", hostname, `.${hostname}`];
  const paths = ["/", ""];
  for (const path of paths) {
    for (const domain of domains) {
      document.cookie = `${name}=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=${
        path || "/"
      }${domain ? `; domain=${domain}` : ""}; SameSite=Lax`;
    }
  }
}

function purgeCookies(): void {
  if (typeof document === "undefined" || !document.cookie) return;
  const names = document.cookie
    .split(";")
    .map((raw) => raw.split("=")[0]?.trim())
    .filter((name): name is string => Boolean(name) && isSessionKey(name));
  names.forEach((name) => {
    try {
      expireCookie(name);
    } catch {
      /* ignore */
    }
  });
}

/**
 * Remove every auth/session artefact from localStorage, sessionStorage and
 * cookies. Safe to call on the server (no-ops).
 */
export function purgeAuthStorage(): void {
  if (typeof window === "undefined") return;
  try {
    purgeStore(window.localStorage);
  } catch {
    /* ignore */
  }
  try {
    purgeStore(window.sessionStorage);
  } catch {
    /* ignore */
  }
  purgeCookies();
}

/** Record that the user explicitly signed out, so hydration never restores a session. */
export function markLoggedOut(): void {
  if (typeof window === "undefined") return;
  try {
    window.localStorage.setItem(LOGGED_OUT_KEY, "1");
  } catch {
    /* ignore */
  }
}

export function isMarkedLoggedOut(): boolean {
  if (typeof window === "undefined") return false;
  try {
    return window.localStorage.getItem(LOGGED_OUT_KEY) === "1";
  } catch {
    return false;
  }
}

/** Clear the logout sentinel — called on every explicit login/register/role switch. */
export function clearLoggedOutMark(): void {
  if (typeof window === "undefined") return;
  try {
    window.localStorage.removeItem(LOGGED_OUT_KEY);
  } catch {
    /* ignore */
  }
}
