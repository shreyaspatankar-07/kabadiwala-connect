"use client";

import React from "react";
import { PortalShell } from "../../components/layout/PortalShell";
import { RecyclerProfileView } from "../../components/views/RecyclerProfileView";

export default function ProfilePage() {
  return (
    <PortalShell requiredRole="recycler">
      <RecyclerProfileView />
    </PortalShell>
  );
}
