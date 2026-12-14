"use client";

import React from "react";
import { PortalShell } from "../../components/layout/PortalShell";
import { AdminVerificationQueueView } from "../../components/views/AdminVerificationQueueView";

export default function AdminLandingPage() {
  return (
    <PortalShell requiredRole="admin">
      <AdminVerificationQueueView />
    </PortalShell>
  );
}
