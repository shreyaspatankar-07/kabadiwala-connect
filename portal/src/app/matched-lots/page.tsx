"use client";

import React from "react";
import { PortalShell } from "../../components/layout/PortalShell";
import { MatchedLotsInboxView } from "../../components/views/MatchedLotsInboxView";

export default function MatchedLotsPage() {
  return (
    <PortalShell requiredRole="recycler">
      <MatchedLotsInboxView />
    </PortalShell>
  );
}
