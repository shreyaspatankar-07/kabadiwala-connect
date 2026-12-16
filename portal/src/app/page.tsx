"use client";

import React, { useEffect } from "react";
import { useRouter } from "next/navigation";
import { useAuth } from "../context/AuthContext";
import { usePortal } from "../context/PortalContext";
import { PortalLoginView } from "../components/PortalLoginView";
import { ScrollLandingHero } from "../components/views/ScrollLandingHero";
import { Loader2 } from "lucide-react";

export default function Home() {
  const { user, isHydrated } = useAuth();
  const { getDefaultRouteForRole, consumeIntendedPath } = usePortal();
  const router = useRouter();

  useEffect(() => {
    if (!isHydrated || !user) return;
    const target = consumeIntendedPath() || getDefaultRouteForRole(user.role);
    router.replace(target);
  }, [isHydrated, user, consumeIntendedPath, getDefaultRouteForRole, router]);

  if (!isHydrated) {
    return (
      <div className="min-h-screen bg-slate-950 flex items-center justify-center text-slate-400">
        <div className="flex items-center gap-2.5 text-sm font-semibold">
          <Loader2 className="w-5 h-5 animate-spin text-emerald-400" />
          <span>Loading Kabadiwala Connect Portal...</span>
        </div>
      </div>
    );
  }

  if (!user) {
    return (
      <>
        <ScrollLandingHero />
        <section id="login-hub" className="scroll-mt-20">
          <PortalLoginView embedded />
        </section>
      </>
    );
  }

  return (
    <div className="min-h-screen bg-slate-950 flex items-center justify-center text-slate-400">
      <div className="flex items-center gap-2.5 text-sm font-semibold">
        <Loader2 className="w-5 h-5 animate-spin text-emerald-400" />
        <span>Redirecting to your portal...</span>
      </div>
    </div>
  );
}
