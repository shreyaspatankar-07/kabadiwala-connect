"use client";

import React from "react";
import { useAuth } from "@/context/AuthContext";
import { PortalShell } from "@/components/layout/PortalShell";
import { CitizenPickupBookingView } from "@/components/views/CitizenPickupBookingView";

export default function CitizenPickupPage() {
  const { user, isHydrated } = useAuth();

  if (isHydrated && user?.role === "public") {
    return (
      <PortalShell requiredRole="public">
        <CitizenPickupBookingView embedded />
      </PortalShell>
    );
  }

  return <CitizenPickupBookingView embedded={false} />;
}
