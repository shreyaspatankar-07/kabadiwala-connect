"use client";

import React, { useEffect } from "react";
import { useRouter } from "next/navigation";
import { useAuth } from "../../context/AuthContext";
import { usePortal } from "../../context/PortalContext";
import { PortalLoginView } from "../../components/PortalLoginView";
import { SESSION_KEY, isMarkedLoggedOut } from "../../lib/authStorage";
import { Loader2 } from "lucide-react";

/**
 * Canonical sign-in entry point.
 *
 * Route guards send unauthenticated visitors here instead of rendering a stale
 * user or an "Access Restricted" panel. If a session is already active, the
 * user is bounced straight to their role's portal (or their intended path).
 */
export default function LoginPage() {
  const { user, isHydrated } = useAuth();
  const { getDefaultRouteForRole, consumeIntendedPath } = usePortal();
  const router = useRouter();

  useEffect(() => {
    if (!isHydrated || !user) return;
    const target = consumeIntendedPath() || getDefaultRouteForRole(user.role);
    router.replace(target);
  }, [isHydrated, user, consumeIntendedPath, getDefaultRouteForRole, router]);

  // Only wait for hydration when there is actually a stored session to restore;
  // an anonymous visitor sees the sign-in card immediately.
  const hasStoredSession =
    typeof window !== "undefined" &&
    !isMarkedLoggedOut() &&
    Boolean(window.localStorage.getItem(SESSION_KEY));

  if (!isHydrated && hasStoredSession) {
    return (
      <div className="min-h-screen bg-slate-950 flex items-center justify-center text-slate-400">
        <div className="flex items-center gap-2.5 text-sm font-semibold">
          <Loader2 className="w-5 h-5 animate-spin text-emerald-400" />
          <span>Loading Kabadiwala Connect Portal...</span>
        </div>
      </div>
    );
  }

  if (user) {
    return (
      <div className="min-h-screen bg-slate-950 flex items-center justify-center text-slate-400">
        <div className="flex items-center gap-2.5 text-sm font-semibold">
          <Loader2 className="w-5 h-5 animate-spin text-emerald-400" />
          <span>Redirecting to your portal...</span>
        </div>
      </div>
    );
  }

  return <PortalLoginView />;
}
