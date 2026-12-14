"use client";

import React from "react";
import { PortalShell } from "../../components/layout/PortalShell";
import { ComplianceAuditsView } from "../../components/views/ComplianceAuditsView";

export default function AuditsAliasPage() {
  return (
    <PortalShell requiredRole="recycler">
      <ComplianceAuditsView />
    </PortalShell>
  );
}
