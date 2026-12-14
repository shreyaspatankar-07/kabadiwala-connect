"use client";

import React from "react";
import { PortalShell } from "../../../components/layout/PortalShell";
import { ComplianceAuditsView } from "../../../components/views/ComplianceAuditsView";

export default function RecyclerAuditsPage() {
  return (
    <PortalShell requiredRole="recycler">
      <ComplianceAuditsView />
    </PortalShell>
  );
}
