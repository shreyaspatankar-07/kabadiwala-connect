"use client";

import React from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useAuth, UserRole } from "../context/AuthContext";
import { useLanguage } from "../context/LanguageContext";
import { deriveDisplayName } from "../lib/displayName";
import {
  LayoutDashboard,
  Inbox,
  QrCode,
  Truck,
  FileBadge,
  ClipboardCheck,
  UserCheck,
  AlertTriangle,
  TrendingUp,
  ShieldAlert,
  BarChart3,
  LucideIcon,
} from "lucide-react";

export interface PortalNavItem {
  id: string;
  href: string;
  label: string;
  icon: LucideIcon;
  matchPaths?: string[];
}

export function getPortalNavItems(role: UserRole, t: Record<string, string>): PortalNavItem[] {
  if (role === "public") {
    return [
      {
        id: "citizen_dashboard",
        href: "/citizen/dashboard",
        label: t.citizenTabDashboard || "Citizen Dashboard",
        icon: LayoutDashboard,
        matchPaths: ["/citizen", "/citizen/dashboard"],
      },
      {
        id: "book_pickup",
        href: "/citizen/pickup",
        label: t.citizenTabPickup || "Book Doorstep Pickup",
        icon: Truck,
        matchPaths: ["/citizen/pickup", "/pickup"],
      },
      {
        id: "citizen_pickups",
        href: "/citizen/bookings",
        label: t.citizenTabPickups || "My Bookings & Track",
        icon: QrCode,
        matchPaths: ["/citizen/bookings"],
      },
    ];
  }

  if (role === "admin") {
    return [
      {
        id: "verification",
        href: "/admin/verification",
        label: t.adminTabVerification || "Recycler Verification",
        icon: UserCheck,
        matchPaths: ["/admin", "/admin/verification"],
      },
      {
        id: "expiry",
        href: "/admin/expiry",
        label: t.adminTabExpiry || "License Expiry Alerts",
        icon: AlertTriangle,
      },
      {
        id: "price_board",
        href: "/admin/price-board",
        label: t.adminTabPrices || "Price Board Control",
        icon: TrendingUp,
      },
      {
        id: "anomalies",
        href: "/admin/anomalies",
        label: t.adminTabAnomalies || "Anomaly Review",
        icon: ShieldAlert,
      },
      {
        id: "analytics",
        href: "/admin/analytics",
        label: t.adminTabAnalytics || "EPR Analytics",
        icon: BarChart3,
      },
    ];
  }

  return [
    {
      id: "dashboard",
      href: "/recycler/dashboard",
      label: t.tabDashboard || "Dashboard",
      icon: LayoutDashboard,
      matchPaths: ["/recycler/dashboard", "/dashboard"],
    },
    {
      id: "inbox",
      href: "/recycler/matched-lots",
      label: t.tabInbox || "Matched Lots",
      icon: Inbox,
      matchPaths: ["/recycler/matched-lots", "/matched-lots"],
    },
    {
      id: "handover",
      href: "/recycler/handover",
      label: t.tabHandover || "Handover Verification",
      icon: QrCode,
      matchPaths: ["/recycler/handover", "/handover"],
    },
    {
      id: "downstream",
      href: "/recycler/processing",
      label: t.tabDownstream || "Downstream Processing",
      icon: Truck,
      matchPaths: ["/recycler/processing", "/processing"],
    },
    {
      id: "profile",
      href: "/recycler/profile",
      label: t.tabProfile || "Profile & Rate Card",
      icon: FileBadge,
      matchPaths: ["/recycler/profile", "/profile"],
    },
    {
      id: "audits",
      href: "/recycler/audits",
      label: t.tabAudits || "Compliance & Audits",
      icon: ClipboardCheck,
      matchPaths: ["/recycler/audits", "/audits"],
    },
  ];
}

export function isNavItemActive(item: PortalNavItem, pathname: string | null, activeTab?: string): boolean {
  if (pathname) {
    if (item.matchPaths && item.matchPaths.includes(pathname)) {
      return true;
    }
    if (pathname === item.href) {
      return true;
    }
  }
  return Boolean(activeTab && activeTab === item.id);
}

interface SidebarProps {
  activeTab?: string;
  setActiveTab?: (tab: string) => void;
}

export function Sidebar({ activeTab, setActiveTab }: SidebarProps) {
  const { user } = useAuth();
  const { t } = useLanguage();
  const pathname = usePathname();

  if (!user) return null;

  const navItems = getPortalNavItems(user.role, t as unknown as Record<string, string>);
  const accentColor =
    user.role === "admin"
      ? "bg-amber-600/20 text-amber-400 border-amber-500/40"
      : user.role === "public"
      ? "bg-teal-600/20 text-teal-400 border-teal-500/40"
      : "bg-emerald-600/20 text-emerald-400 border-emerald-500/40";

  const displayName =
    (user.name || "").trim() || deriveDisplayName(user.email, "Kabadiwala Connect User");

  return (
    <aside className="hidden md:flex md:w-64 flex-col bg-slate-900 border-r border-slate-800 flex-shrink-0">
      <div className="p-4 border-b border-slate-800/80">
        <div className="text-[11px] font-black uppercase tracking-wider text-slate-400">
          {user.role === "admin"
            ? "Government Admin Portal"
            : user.role === "public"
            ? "Citizen Portal"
            : "Authorized Recycler Portal"}
        </div>
        <div className="text-xs font-bold text-white mt-0.5 truncate" data-testid="sidebar-user-name">
          {displayName}
        </div>
        {user.recyclerId && (
          <div className="text-[11px] font-mono text-emerald-400 mt-0.5">{user.recyclerId}</div>
        )}
      </div>

      <nav className="flex-1 p-3 space-y-1 overflow-y-auto">
        {navItems.map((item) => {
          const Icon = item.icon;
          const active = isNavItemActive(item, pathname, activeTab);
          return (
            <Link
              key={item.id}
              href={item.href}
              data-testid={`nav-${item.id}`}
              onClick={() => {
                if (setActiveTab) setActiveTab(item.id);
              }}
              className={`w-full flex items-center gap-3 px-3.5 py-2.5 rounded-xl text-xs font-bold border transition ${
                active
                  ? accentColor
                  : "border-transparent text-slate-400 hover:text-white hover:bg-slate-800/70"
              }`}
            >
              <Icon className="w-4 h-4 flex-shrink-0" />
              <span className="truncate">{item.label}</span>
            </Link>
          );
        })}
      </nav>

      <div className="p-4 border-t border-slate-800 text-[11px] text-slate-500">
        E-Waste (Management) Rules, 2022 • CPCB Traceability
      </div>
    </aside>
  );
}
