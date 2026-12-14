"use client";

import React from "react";
import { PortalShell } from "../../../components/layout/PortalShell";
import { AdminAnalyticsView } from "../../../components/views/AdminAnalyticsView";

export default function AdminAnalyticsPage() {
  return (
    <PortalShell requiredRole="admin">
      <AdminAnalyticsView />
    </PortalShell>
  );
}
