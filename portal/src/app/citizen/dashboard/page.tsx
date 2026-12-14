"use client";

import React, { useState } from "react";
import { useRouter } from "next/navigation";
import { PortalShell } from "../../../components/layout/PortalShell";
import { PublicDashboardView } from "../../../components/views/PublicDashboardView";

export default function CitizenDashboardPage() {
  const router = useRouter();
  const [activeTab, setActiveTab] = useState<string>("citizen_dashboard");

  const handleSetTab = (tab: string) => {
    if (tab === "book_pickup") {
      router.push("/citizen/pickup");
      return;
    }
    if (tab === "citizen_pickups") {
      router.push("/citizen/bookings");
      return;
    }
    setActiveTab(tab);
  };

  return (
    <PortalShell requiredRole="public">
      <PublicDashboardView activeTab={activeTab} setActiveTab={handleSetTab} />
    </PortalShell>
  );
}
