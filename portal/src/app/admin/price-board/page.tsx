"use client";

import React from "react";
import { PortalShell } from "../../../components/layout/PortalShell";
import { AdminPriceBoardView } from "../../../components/views/AdminPriceBoardView";

export default function AdminPriceBoardPage() {
  return (
    <PortalShell requiredRole="admin">
      <AdminPriceBoardView />
    </PortalShell>
  );
}
