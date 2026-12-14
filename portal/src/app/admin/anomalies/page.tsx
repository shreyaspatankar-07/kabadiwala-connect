"use client";

import React from "react";
import { PortalShell } from "../../../components/layout/PortalShell";
import { AdminAnomalyReviewView } from "../../../components/views/AdminAnomalyReviewView";

export default function AdminAnomaliesPage() {
  return (
    <PortalShell requiredRole="admin">
      <AdminAnomalyReviewView />
    </PortalShell>
  );
}
