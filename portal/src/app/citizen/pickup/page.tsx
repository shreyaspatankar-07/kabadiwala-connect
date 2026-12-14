"use client";

import React from "react";
import { PortalShell } from "../../../components/layout/PortalShell";
import { CitizenPickupBookingView } from "../../../components/views/CitizenPickupBookingView";

export default function CitizenPortalPickupPage() {
  return (
    <PortalShell requiredRole="public">
      <CitizenPickupBookingView embedded />
    </PortalShell>
  );
}
