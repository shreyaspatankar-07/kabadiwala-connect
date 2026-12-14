"use client";

import React from "react";
import { PortalShell } from "../../../components/layout/PortalShell";
import { RecyclerProfileView } from "../../../components/views/RecyclerProfileView";

export default function RecyclerProfilePage() {
  return (
    <PortalShell requiredRole="recycler">
      <RecyclerProfileView />
    </PortalShell>
  );
}
