"use client";

import React from "react";
import { useRouter } from "next/navigation";
import { useAuth } from "../context/AuthContext";
import { useLanguage } from "../context/LanguageContext";
import { Locale } from "../lib/i18n";
import { initialsOf } from "../lib/displayName";
import { LogOut, Globe } from "lucide-react";

export function Navbar() {
  const { user, logout } = useAuth();
  const { locale, setLocale, t } = useLanguage();
  const router = useRouter();

  return (
    <header className="bg-slate-900 text-white border-b border-slate-800 sticky top-0 z-50">
      <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 h-16 flex items-center justify-between">
        {/* Brand */}
        <div className="flex items-center space-x-3">
          <div className="w-10 h-10 rounded-xl bg-emerald-600 flex items-center justify-center font-black text-xl shadow-lg shadow-emerald-900/50">
            KC
          </div>
          <div>
            <div className="flex items-center space-x-2">
              <span className="font-extrabold text-lg tracking-tight bg-gradient-to-r from-emerald-400 to-teal-200 bg-clip-text text-transparent">
                {t.brandName}
              </span>
              <span className="text-xs px-2 py-0.5 rounded-full bg-emerald-950 text-emerald-300 border border-emerald-700/60 font-medium">
                {t.eprPortalBadge}
              </span>
            </div>
            <p className="text-xs text-slate-400 hidden sm:block">
              {t.ministry}
            </p>
          </div>
        </div>

        {/* Actions */}
        <div className="flex items-center space-x-3">
          {/* Language Selector */}
          <div className="flex items-center bg-slate-800 rounded-lg p-1 border border-slate-700">
            <Globe className="w-4 h-4 text-slate-400 ml-1.5 mr-1" />
            {(["mr", "hi", "en"] as Locale[]).map((l) => (
              <button
                key={l}
                data-testid={`btn-lang-${l}`}
                onClick={() => setLocale(l)}
                className={`px-2.5 py-1 text-xs font-bold rounded-md transition-all ${
                  locale === l
                    ? "bg-emerald-600 text-white shadow"
                    : "text-slate-300 hover:text-white"
                }`}
              >
                {l === "mr" ? "मराठी" : l === "hi" ? "हिंदी" : "EN"}
              </button>
            ))}
          </div>

          {/* User Profile / Logout */}
          {user ? (
            <div className="flex items-center space-x-2 pl-2 border-l border-slate-700">
              <div
                className="w-8 h-8 rounded-full bg-emerald-800 border border-emerald-600 flex items-center justify-center text-xs font-bold text-emerald-200"
                data-testid="avatar-initials"
              >
                {initialsOf(user.name, initialsOf(user.email, "KC"))}
              </div>
              <button
                type="button"
                data-testid="btn-logout"
                onClick={() => logout("/login")}
                className="p-1.5 text-slate-400 hover:text-red-400 transition rounded-lg hover:bg-slate-800"
                title={t.btnSignOut}
                aria-label={t.btnSignOut}
              >
                <LogOut className="w-4 h-4" />
              </button>
            </div>
          ) : (
            <button
              type="button"
              data-testid="btn-nav-login"
              onClick={() => router.push("/login")}
              className="px-3.5 py-1.5 bg-emerald-600 hover:bg-emerald-500 text-white rounded-xl text-xs font-extrabold transition shadow shadow-emerald-950"
            >
              {t.btnLogin}
            </button>
          )}
        </div>
      </div>
    </header>
  );
}
