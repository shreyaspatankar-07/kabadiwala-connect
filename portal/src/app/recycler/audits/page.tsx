"use client";

import React, { useEffect } from "react";
import { useRouter } from "next/navigation";
import { useAuth } from "../../../context/AuthContext";
import { Navbar } from "../../../components/Navbar";
import { Sidebar } from "../../../components/Sidebar";
import { ComplianceAuditsView } from "../../../components/views/ComplianceAuditsView";

export default function RecyclerAuditsPage() {
  const { user } = useAuth();
  const router = useRouter();

  useEffect(() => {
    const saved = typeof window !== "undefined" ? localStorage.getItem("kc_portal_session") : null;
    if (!saved && !user) {
      router.replace("/");
    }
  }, [user, router]);

  if (!user) {
    return null;
  }

  return (
    <div className="min-h-screen bg-slate-950 flex flex-col">
      <Navbar />
      <div className="flex-1 flex overflow-hidden">
        <Sidebar
          activeTab="audits"
          setActiveTab={() => {
            router.push("/");
          }}
        />
        <main className="flex-1 overflow-y-auto p-4 sm:p-6 lg:p-8 max-w-7xl mx-auto w-full pb-20 md:pb-8">
          <ComplianceAuditsView />
        </main>
      </div>
    </div>
  );
}
