"use client";

import React from "react";
import { PortalShell } from "../../../components/layout/PortalShell";
import { DownstreamTrackingView } from "../../../components/views/DownstreamTrackingView";

export default function RecyclerProcessingPage() {
  return (
    <PortalShell requiredRole="recycler">
      <DownstreamTrackingView />
    </PortalShell>
  );
}
