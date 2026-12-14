"use client";

import React, { useEffect } from "react";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useAuth, UserRole } from "../../context/AuthContext";
import { useLanguage } from "../../context/LanguageContext";
import { usePortal } from "../../context/PortalContext";
import { Navbar } from "../Navbar";
import { Sidebar, getPortalNavItems, isNavItemActive } from "../Sidebar";
import { INTENDED_PATH_KEY } from "../../lib/authStorage";
import { ShieldAlert, ArrowLeft, Loader2, LogOut } from "lucide-react";

interface PortalShellProps {
  requiredRole?: UserRole;
  children: React.ReactNode;
}

export function PortalShell({ requiredRole, children }: PortalShellProps) {
  const { user, isHydrated, logout } = useAuth();
  const { t } = useLanguage();
  const { getDefaultRouteForRole } = usePortal();
  const pathname = usePathname();
  const router = useRouter();

  // Unauthenticated access to a protected route must never render a stale user
  // or the Access Restricted panel — send them to /login, remembering where
  // they were headed so login can bounce them back.
  useEffect(() => {
    if (!isHydrated || user) return;
    if (typeof window !== "undefined" && pathname) {
      try {
        window.sessionStorage.setItem(INTENDED_PATH_KEY, pathname);
      } catch {
        /* ignore */
      }
    }
    router.replace("/login");
  }, [isHydrated, user, pathname, router]);

  if (!isHydrated) {
    return (
      <div className="min-h-screen bg-slate-950 flex items-center justify-center text-slate-400">
        <div className="flex items-center gap-2.5 text-sm font-semibold">
          <Loader2 className="w-5 h-5 animate-spin text-emerald-400" />
          <span>Loading Kabadiwala Connect Portal...</span>
        </div>
      </div>
    );
  }

  if (!user) {
    return (
      <div className="min-h-screen bg-slate-950 flex items-center justify-center text-slate-400">
        <div className="flex items-center gap-2.5 text-sm font-semibold">
          <Loader2 className="w-5 h-5 animate-spin text-emerald-400" />
          <span>Redirecting to sign in...</span>
        </div>
      </div>
    );
  }

  if (requiredRole && user.role !== requiredRole) {
    const homeHref = getDefaultRouteForRole(user.role);
    return (
      <div className="min-h-screen bg-slate-950 flex flex-col">
        <Navbar />
        <div className="flex-1 flex overflow-hidden">
          <Sidebar />
          <main className="flex-1 flex items-center justify-center p-6">
            <div className="max-w-md w-full bg-slate-900 border border-slate-800 rounded-2xl p-6 text-center space-y-4">
              <div className="w-12 h-12 rounded-2xl bg-amber-500/20 text-amber-400 flex items-center justify-center mx-auto">
                <ShieldAlert className="w-6 h-6" />
              </div>
              <h2 className="text-lg font-black text-white">Access Restricted</h2>
              <p className="text-xs text-slate-400 leading-relaxed">
                This route is restricted to{" "}
                <span className="font-bold text-slate-200">
                  {requiredRole === "admin"
                    ? "Government Admin"
                    : requiredRole === "recycler"
                    ? "Authorized Recycler"
                    : "Public / Citizen"}
                </span>{" "}
                accounts. You are currently signed in as{" "}
                <span className="font-bold text-emerald-400">{user.role}</span>.
              </p>
              <div className="flex flex-col sm:flex-row items-stretch sm:items-center justify-center gap-2.5 pt-1">
                <Link
                  href={homeHref}
                  className="inline-flex items-center justify-center gap-2 px-4 py-2.5 rounded-xl bg-emerald-600 hover:bg-emerald-500 text-white text-xs font-bold transition"
                >
                  <ArrowLeft className="w-4 h-4" />
                  Go to Your Portal
                </Link>
                <button
                  type="button"
                  data-testid="btn-switch-account"
                  onClick={() => logout("/login")}
                  className="inline-flex items-center justify-center gap-2 px-4 py-2.5 rounded-xl bg-slate-800 hover:bg-slate-700 border border-slate-700 text-slate-200 text-xs font-bold transition"
                >
                  <LogOut className="w-4 h-4" />
                  Logout &amp; Switch Account
                </button>
              </div>
            </div>
          </main>
        </div>
      </div>
    );
  }

  const navItems = getPortalNavItems(user.role, t as unknown as Record<string, string>);
  const mobileActiveColor =
    user.role === "admin"
      ? "text-amber-400"
      : user.role === "public"
      ? "text-teal-400"
      : "text-emerald-400";

  return (
    <div className="min-h-screen bg-slate-950 flex flex-col">
      <Navbar />

      <div className="flex-1 flex overflow-hidden">
        <Sidebar />

        <main className="flex-1 overflow-y-auto p-4 sm:p-6 lg:p-8 max-w-7xl mx-auto w-full pb-20 md:pb-8">
          {children}
        </main>
      </div>

      {/* Mobile Bottom Nav */}
      <nav className="md:hidden fixed bottom-0 left-0 right-0 bg-slate-900 border-t border-slate-800 px-2 py-1.5 flex justify-around z-50">
        {navItems.slice(0, 5).map((item) => {
          const Icon = item.icon;
          const active = isNavItemActive(item, pathname);
          return (
            <Link
              key={item.id}
              href={item.href}
              className={`flex flex-col items-center p-1.5 rounded-lg text-[10px] font-bold min-w-[56px] ${
                active ? mobileActiveColor : "text-slate-400"
              }`}
            >
              <Icon className="w-4 h-4 mb-0.5" />
              <span className="truncate max-w-[60px]">{item.label.split(" ")[0]}</span>
            </Link>
          );
        })}
      </nav>
    </div>
  );
}
