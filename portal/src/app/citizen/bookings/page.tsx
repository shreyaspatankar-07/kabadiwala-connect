"use client";

import React, { useState } from "react";
import { useRouter } from "next/navigation";
import { PortalShell } from "../../../components/layout/PortalShell";
import { PublicDashboardView } from "../../../components/views/PublicDashboardView";

export default function CitizenBookingsPage() {
  const router = useRouter();
  const [activeTab, setActiveTab] = useState<string>("citizen_pickups");

  const handleSetTab = (tab: string) => {
    if (tab === "book_pickup") {
      router.push("/citizen/pickup");
      return;
    }
    if (tab === "citizen_dashboard") {
      router.push("/citizen/dashboard");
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
