"use client";

import React from "react";
import { PortalShell } from "../../../components/layout/PortalShell";
import { AdminExpiryAlertsView } from "../../../components/views/AdminExpiryAlertsView";

export default function AdminExpiryPage() {
  return (
    <PortalShell requiredRole="admin">
      <AdminExpiryAlertsView />
    </PortalShell>
  );
}
