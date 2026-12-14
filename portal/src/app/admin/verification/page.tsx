"use client";

import React from "react";
import { PortalShell } from "../../../components/layout/PortalShell";
import { AdminVerificationQueueView } from "../../../components/views/AdminVerificationQueueView";

export default function AdminVerificationPage() {
  return (
    <PortalShell requiredRole="admin">
      <AdminVerificationQueueView />
    </PortalShell>
  );
}
