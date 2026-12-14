"use client";

import React, { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { useAuth } from "../context/AuthContext";
import { usePortal } from "../context/PortalContext";
import { PortalLoginView } from "../components/PortalLoginView";
import { PortalShell } from "../components/layout/PortalShell";
import { PublicDashboardView } from "../components/views/PublicDashboardView";
import { Loader2 } from "lucide-react";

export default function Home() {
  const { user, isHydrated } = useAuth();
  const { getDefaultRouteForRole, consumeIntendedPath } = usePortal();
  const router = useRouter();
  const [citizenTab, setCitizenTab] = useState<string>("citizen_dashboard");

  useEffect(() => {
    if (!isHydrated || !user) return;
    if (user.role === "recycler" || user.role === "admin") {
      const target = consumeIntendedPath() || getDefaultRouteForRole(user.role);
      router.replace(target);
    }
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
    return <PortalLoginView />;
  }

  if (user.role === "recycler" || user.role === "admin") {
    return (
      <div className="min-h-screen bg-slate-950 flex items-center justify-center text-slate-400">
        <div className="flex items-center gap-2.5 text-sm font-semibold">
          <Loader2 className="w-5 h-5 animate-spin text-emerald-400" />
          <span>Redirecting to your portal...</span>
        </div>
      </div>
    );
  }

  return (
    <PortalShell requiredRole="public">
      <PublicDashboardView activeTab={citizenTab} setActiveTab={setCitizenTab} />
    </PortalShell>
  );
}
