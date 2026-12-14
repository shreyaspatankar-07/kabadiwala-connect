"use client";

import React from "react";
import { PortalShell } from "../../../components/layout/PortalShell";
import { HandoverConfirmationView } from "../../../components/views/HandoverConfirmationView";

export default function RecyclerHandoverPage() {
  return (
    <PortalShell requiredRole="recycler">
      <HandoverConfirmationView />
    </PortalShell>
  );
}
