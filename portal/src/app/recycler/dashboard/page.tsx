"use client";

import React from "react";
import { PortalShell } from "../../../components/layout/PortalShell";
import { RecyclerDashboardView } from "../../../components/views/RecyclerDashboardView";

export default function RecyclerDashboardPage() {
  return (
    <PortalShell requiredRole="recycler">
      <RecyclerDashboardView />
    </PortalShell>
  );
}
