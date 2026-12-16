"use client";

import React, { useEffect, useState } from "react";
import Link from "next/link";
import { useAuth, UserRole } from "../context/AuthContext";
import { useLanguage } from "../context/LanguageContext";
import { usePortal } from "../context/PortalContext";
import { Navbar } from "./Navbar";
import { prewarmBackend } from "../lib/api";
import {
  Building2,
  ShieldCheck,
  User,
  Smartphone,
  KeyRound,
  ChevronRight,
  AlertTriangle,
  ArrowRight,
} from "lucide-react";

interface PortalLoginViewProps {
  defaultRole?: UserRole;
  explicitNext?: string;
  /**
   * When true the view is rendered inside a host page that already provides its
   * own navigation (the scroll landing hero). The view's own <Navbar /> is
   * omitted and the outer shell is de-emphasised so the host navbar stays the
   * single source of navigation.
   */
  embedded?: boolean;
}

export function PortalLoginView({
  defaultRole = "recycler",
  explicitNext,
  embedded = false,
}: PortalLoginViewProps) {
  const { login, register, sessionExpiredMessage, clearSessionExpiredMessage } = useAuth();
  const { t } = useLanguage();
  const { navigateAfterLogin } = usePortal();

  const [loginRole, setLoginRole] = useState<UserRole>(defaultRole);
  const [isRegisterMode, setIsRegisterMode] = useState(false);

  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [name, setName] = useState("");
  const [phone, setPhone] = useState("");
  const [address, setAddress] = useState("");
  const [errorMsg, setErrorMsg] = useState("");
  const [loading, setLoading] = useState(false);

  // Wake the (Render-hosted) backend while the visitor is still reading or
  // typing, so pressing Sign In does not pay a 30s cold start. Silent and
  // non-blocking: a failed probe never affects the page.
  useEffect(() => {
    prewarmBackend();
  }, []);

  const handleRoleSelect = (role: UserRole) => {
    setLoginRole(role);
    setErrorMsg("");
    clearSessionExpiredMessage();
    setIsRegisterMode(false);
    setEmail("");
    setPassword("");
  };

  const resolveEffectiveRole = (submittedEmail: string): UserRole => {
    if (submittedEmail.includes("admin")) return "admin";
    if (submittedEmail.includes("citizen")) return "public";
    return loginRole;
  };

  const handleLoginSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg("");
    clearSessionExpiredMessage();
    setLoading(true);
    try {
      await login(email, loginRole, password);
      const effectiveRole = resolveEffectiveRole(email);
      navigateAfterLogin(effectiveRole, explicitNext);
    } catch (err) {
      setErrorMsg(
        err instanceof Error && err.message
          ? err.message
          : "Authentication failed. Please try again."
      );
    } finally {
      setLoading(false);
    }
  };

  /**
   * Demo shortcuts are the only place a canned identity is allowed. If the
   * backend is asleep or unreachable the demo still works locally, and it keeps
   * the demo account's own name (never the real user's email).
   */
  const runDemoLogin = async (demoEmail: string, role: UserRole, demoPassword?: string) => {
    setEmail(demoEmail);
    setPassword(demoPassword || "");
    setErrorMsg("");
    clearSessionExpiredMessage();
    try {
      await login(demoEmail, role, demoPassword, undefined, { demo: true });
    } catch {
      await login(demoEmail, role, undefined, undefined, { demo: true });
    }
    navigateAfterLogin(role, explicitNext);
  };

  const handleRegisterSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg("");
    clearSessionExpiredMessage();
    setLoading(true);
    try {
      const ok = await register(name, email, password, phone, address);
      if (ok) {
        navigateAfterLogin("public", explicitNext);
      } else {
        setErrorMsg("Failed to create account. Ensure all fields are filled.");
      }
    } catch (err) {
      setErrorMsg(
        err instanceof Error && err.message ? err.message : "Registration error."
      );
    } finally {
      setLoading(false);
    }
  };

  return (
    <div
      className={
        embedded
          ? "relative flex flex-col justify-between py-6"
          : "min-h-screen bg-slate-950 flex flex-col justify-between"
      }
      data-embedded={embedded ? "true" : "false"}
    >
      {!embedded && <Navbar />}

      <main className={embedded ? "flex-1 flex items-center justify-center px-4 sm:px-6 lg:px-8" : "flex-1 flex items-center justify-center p-4 sm:p-6 lg:p-8"}>
        <div
          className={`border rounded-3xl p-6 sm:p-8 max-w-2xl w-full shadow-2xl space-y-7 ${
            embedded
              ? "bg-[#04130f]/95 border-emerald-900/70 shadow-[0_34px_90px_-24px_rgba(0,0,0,0.92)]"
              : "bg-slate-900 border-slate-800"
          }`}
        >
          {/* Main Header */}
          <div className="text-center space-y-2">
            <div className="w-14 h-14 bg-emerald-600 rounded-2xl mx-auto flex items-center justify-center font-black text-2xl text-white shadow-lg shadow-emerald-900/50">
              KC
            </div>
            <h1 className="text-2xl sm:text-3xl font-black text-white tracking-tight">
              Kabadiwala Connect Portal
            </h1>
            <p className="text-xs text-slate-400 max-w-md mx-auto">
              Step 1: Choose your access role to enter the verified digital circular economy ecosystem.
            </p>
          </div>

          {sessionExpiredMessage && (
            <div
              data-testid="session-expired-banner"
              className="p-3.5 bg-amber-950/70 border border-amber-500/60 text-amber-200 text-xs font-bold rounded-2xl flex items-center gap-2.5"
            >
              <AlertTriangle className="w-4 h-4 text-amber-400 flex-shrink-0" />
              <span>{sessionExpiredMessage}</span>
            </div>
          )}

          {/* STEP 1: 3 Role Selector Cards */}
          <div className="space-y-2">
            <label className="text-xs font-bold text-slate-300 block uppercase tracking-wider">
              Select Your Role
            </label>

            <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
              {/* Role 1: Citizen */}
              <button
                type="button"
                data-testid="select-role-public"
                onClick={() => handleRoleSelect("public")}
                className={`p-4 rounded-2xl border text-left transition-all relative flex flex-col justify-between ${
                  loginRole === "public"
                    ? "bg-teal-950/60 border-teal-500 shadow-lg shadow-teal-950/50 ring-2 ring-teal-500/30"
                    : "bg-slate-800/60 border-slate-700/80 hover:border-slate-600"
                }`}
              >
                <div>
                  <div className="w-10 h-10 rounded-xl bg-teal-500/20 text-teal-400 flex items-center justify-center font-bold mb-3">
                    <User className="w-5 h-5" />
                  </div>
                  <div className="text-sm font-black text-white">Public / Citizen</div>
                  <p className="text-[11px] text-slate-400 mt-1 leading-snug">
                    Households booking doorstep scrap pickup & earning cash.
                  </p>
                </div>
                <div className="mt-3 pt-2 border-t border-slate-700/50 flex items-center justify-between text-[11px] font-bold text-teal-400">
                  <span>{loginRole === "public" ? "Selected" : "Select Role"}</span>
                  <ChevronRight className="w-3.5 h-3.5" />
                </div>
              </button>

              {/* Role 2: Recycler */}
              <button
                type="button"
                data-testid="select-role-recycler"
                onClick={() => handleRoleSelect("recycler")}
                className={`p-4 rounded-2xl border text-left transition-all relative flex flex-col justify-between ${
                  loginRole === "recycler"
                    ? "bg-emerald-950/60 border-emerald-500 shadow-lg shadow-emerald-950/50 ring-2 ring-emerald-500/30"
                    : "bg-slate-800/60 border-slate-700/80 hover:border-slate-600"
                }`}
              >
                <div>
                  <div className="w-10 h-10 rounded-xl bg-emerald-500/20 text-emerald-400 flex items-center justify-center font-bold mb-3">
                    <Building2 className="w-5 h-5" />
                  </div>
                  <div className="text-sm font-black text-white">Authorized Recycler</div>
                  <p className="text-[11px] text-slate-400 mt-1 leading-snug">
                    CPCB/SPCB licensed aggregators managing lots & EPR.
                  </p>
                </div>
                <div className="mt-3 pt-2 border-t border-slate-700/50 flex items-center justify-between text-[11px] font-bold text-emerald-400">
                  <span>{loginRole === "recycler" ? "Selected" : "Select Role"}</span>
                  <ChevronRight className="w-3.5 h-3.5" />
                </div>
              </button>

              {/* Role 3: Admin */}
              <button
                type="button"
                data-testid="select-role-admin"
                onClick={() => handleRoleSelect("admin")}
                className={`p-4 rounded-2xl border text-left transition-all relative flex flex-col justify-between ${
                  loginRole === "admin"
                    ? "bg-amber-950/60 border-amber-500 shadow-lg shadow-amber-950/50 ring-2 ring-amber-500/30"
                    : "bg-slate-800/60 border-slate-700/80 hover:border-slate-600"
                }`}
              >
                <div>
                  <div className="w-10 h-10 rounded-xl bg-amber-500/20 text-amber-400 flex items-center justify-center font-bold mb-3">
                    <ShieldCheck className="w-5 h-5" />
                  </div>
                  <div className="text-sm font-black text-white">Govt Admin</div>
                  <p className="text-[11px] text-slate-400 mt-1 leading-snug">
                    EPR compliance & anomaly audit.
                  </p>
                </div>
                <div className="mt-3 pt-2 border-t border-slate-700/50 flex items-center justify-between text-[11px] font-bold text-amber-400">
                  <span>{loginRole === "admin" ? "Selected" : "Select Role"}</span>
                  <ChevronRight className="w-3.5 h-3.5" />
                </div>
              </button>
            </div>
          </div>

          {/* Public Citizen Pickup Quick Link (No Login Required) */}
          <div className="flex items-center justify-between gap-3 px-4 py-3 rounded-2xl bg-teal-950/30 border border-teal-500/30">
            <div className="text-xs text-teal-200">
              <span className="font-bold">Citizen Doorstep Pickup:</span> Book a scrap pickup directly without logging in.
            </div>
            <Link
              href="/pickup"
              className="px-3 py-1.5 rounded-xl bg-teal-600 hover:bg-teal-500 text-white text-xs font-bold whitespace-nowrap inline-flex items-center gap-1.5 transition"
            >
              Book Pickup <ArrowRight className="w-3.5 h-3.5" />
            </Link>
          </div>

          {/* STEP 2: Respective Credentials & Login Form */}
          <div className="bg-slate-800/50 border border-slate-700/70 rounded-2xl p-5 sm:p-6 space-y-5">
            {/* Role Header Banner */}
            <div className="flex flex-wrap items-center justify-between gap-2 border-b border-slate-700/70 pb-3">
              <div className="flex items-center gap-2">
                <KeyRound className="w-4 h-4 text-emerald-400" />
                <span className="text-xs font-black text-white uppercase tracking-wider">
                  Step 2: Enter{" "}
                  {loginRole === "public"
                    ? "Citizen"
                    : loginRole === "admin"
                    ? "Admin"
                    : "Recycler"}{" "}
                  Credentials
                </span>
              </div>

              {/* Quick 1-Click Demo Shortcut */}
              <div className="flex flex-wrap items-center gap-2">
                {loginRole === "recycler" && (
                  <>
                    {[
                      { id: "REC-A", label: "Recycler A", email: "recycler-a@kabadiwaconnect.xyz" },
                      { id: "REC-B", label: "Recycler B", email: "recycler-b@kabadiwaconnect.xyz" },
                      { id: "REC-C", label: "Recycler C", email: "recycler-c@kabadiwaconnect.xyz" },
                    ].map((acct) => (
                      <button
                        key={acct.id}
                        type="button"
                        data-testid={`btn-demo-${acct.id.toLowerCase()}`}
                        onClick={async () => {
                          setEmail(acct.email);
                          setPassword("recycler123");
                          clearSessionExpiredMessage();
                          await runDemoLogin(acct.email, "recycler", "recycler123");
                        }}
                        className="px-2.5 py-1 bg-emerald-600 hover:bg-emerald-500 text-white text-[11px] font-bold rounded-lg transition shadow"
                      >
                        {acct.label}
                      </button>
                    ))}
                  </>
                )}
                {loginRole === "admin" && (
                  <button
                    type="button"
                    data-testid="btn-demo-admin"
                    onClick={async () => {
                      clearSessionExpiredMessage();
                      await runDemoLogin("admin@kabadiwala.in", "admin");
                    }}
                    className="px-2.5 py-1 bg-amber-600 hover:bg-amber-500 text-white text-[11px] font-bold rounded-lg transition shadow"
                  >
                    1-Click Admin Demo
                  </button>
                )}
                {loginRole === "public" && (
                  <button
                    type="button"
                    data-testid="btn-demo-citizen"
                    onClick={async () => {
                      clearSessionExpiredMessage();
                      await runDemoLogin("citizen@mumbai.gov.in", "public");
                    }}
                    className="px-2.5 py-1 bg-teal-600 hover:bg-teal-500 text-white text-[11px] font-bold rounded-lg transition shadow"
                  >
                    1-Click Citizen Demo
                  </button>
                )}
              </div>
            </div>

            {loginRole === "recycler" && (
              <div className="p-3 bg-emerald-950/40 border border-emerald-500/30 rounded-xl text-xs text-slate-300 space-y-1">
                <div className="font-bold text-emerald-400">
                  Authorized Recycler Demo Accounts (Password: recycler123):
                </div>
                <div className="font-mono text-[11px] text-white">
                  REC-A: <span className="text-emerald-300 font-bold">recycler-a@kabadiwaconnect.xyz</span> • REC-B:{" "}
                  <span className="text-emerald-300 font-bold">recycler-b@kabadiwaconnect.xyz</span> • REC-C:{" "}
                  <span className="text-emerald-300 font-bold">recycler-c@kabadiwaconnect.xyz</span>
                </div>
              </div>
            )}

            {loginRole === "admin" && (
              <div className="p-3 bg-amber-950/40 border border-amber-500/30 rounded-xl text-xs text-slate-300">
                <div className="font-bold text-amber-400">Hardcoded Demo Credentials:</div>
                <div className="font-mono mt-0.5 text-white">
                  Email: <span className="text-amber-300 font-bold">admin@kabadiwala.in</span> | Password:{" "}
                  <span className="text-amber-300 font-bold">admin123</span>
                </div>
              </div>
            )}

            {loginRole === "public" && (
              <div className="flex border-b border-slate-700">
                <button
                  type="button"
                  onClick={() => setIsRegisterMode(false)}
                  className={`flex-1 py-2 text-xs font-bold border-b-2 transition ${
                    !isRegisterMode
                      ? "border-teal-500 text-teal-400"
                      : "border-transparent text-slate-400 hover:text-white"
                  }`}
                >
                  Citizen Sign In
                </button>
                <button
                  type="button"
                  onClick={() => setIsRegisterMode(true)}
                  className={`flex-1 py-2 text-xs font-bold border-b-2 transition ${
                    isRegisterMode
                      ? "border-teal-500 text-teal-400"
                      : "border-transparent text-slate-400 hover:text-white"
                  }`}
                >
                  Create New Account (Register)
                </button>
              </div>
            )}

            {loginRole === "public" && isRegisterMode ? (
              <form onSubmit={handleRegisterSubmit} className="space-y-3.5">
                <div>
                  <label className="text-xs font-bold text-slate-300 block mb-1">Full Name</label>
                  <input
                    type="text"
                    required
                    value={name}
                    onChange={(e) => setName(e.target.value)}
                    placeholder="e.g. Sunita Sharma"
                    className="w-full bg-slate-800 border border-slate-700 rounded-xl px-4 py-2 text-white text-sm font-semibold focus:outline-none focus:border-teal-500"
                  />
                </div>

                <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                  <div>
                    <label className="text-xs font-bold text-slate-300 block mb-1">
                      Email Address
                    </label>
                    <input
                      type="email"
                      required
                      value={email}
                      onChange={(e) => setEmail(e.target.value)}
                      placeholder="citizen@mumbai.gov.in"
                      className="w-full bg-slate-800 border border-slate-700 rounded-xl px-4 py-2 text-white text-sm font-semibold focus:outline-none focus:border-teal-500"
                    />
                  </div>
                  <div>
                    <label className="text-xs font-bold text-slate-300 block mb-1">
                      Phone Number
                    </label>
                    <input
                      type="tel"
                      required
                      value={phone}
                      onChange={(e) => setPhone(e.target.value)}
                      placeholder="+91 98765 43210"
                      className="w-full bg-slate-800 border border-slate-700 rounded-xl px-4 py-2 text-white text-sm font-semibold focus:outline-none focus:border-teal-500"
                    />
                  </div>
                </div>

                <div>
                  <label className="text-xs font-bold text-slate-300 block mb-1">
                    Address / District
                  </label>
                  <input
                    type="text"
                    required
                    value={address}
                    onChange={(e) => setAddress(e.target.value)}
                    placeholder="e.g. Bandra West, Mumbai, Maharashtra"
                    className="w-full bg-slate-800 border border-slate-700 rounded-xl px-4 py-2 text-white text-sm font-semibold focus:outline-none focus:border-teal-500"
                  />
                </div>

                <div>
                  <label className="text-xs font-bold text-slate-300 block mb-1">
                    Create Password
                  </label>
                  <input
                    type="password"
                    required
                    value={password}
                    onChange={(e) => setPassword(e.target.value)}
                    placeholder="Minimum 6 characters"
                    className="w-full bg-slate-800 border border-slate-700 rounded-xl px-4 py-2 text-white text-sm font-semibold focus:outline-none focus:border-teal-500"
                  />
                </div>

                {errorMsg && (
                  <div className="p-2.5 bg-red-950/60 border border-red-700 text-red-300 text-xs rounded-xl">
                    {errorMsg}
                  </div>
                )}

                <button
                  type="submit"
                  disabled={loading}
                  className="w-full bg-teal-600 hover:bg-teal-500 text-white font-extrabold py-3 rounded-xl shadow-lg shadow-teal-900/40 text-sm transition"
                >
                  {loading ? "Registering Account..." : "Create Account & Enter Portal"}
                </button>
              </form>
            ) : (
              <form onSubmit={handleLoginSubmit} autoComplete="off" className="space-y-4">
                <div>
                  <label className="text-xs font-bold text-slate-300 block mb-1">
                    {t.emailPlaceholder}
                  </label>
                  <input
                    type="email"
                    required
                    autoComplete="off"
                    value={email}
                    onChange={(e) => setEmail(e.target.value)}
                    placeholder="Enter your email address"
                    data-testid="input-email"
                    className="w-full bg-slate-800 border border-slate-700 rounded-xl px-4 py-2.5 text-white text-sm font-semibold focus:outline-none focus:border-emerald-500"
                  />
                </div>

                <div>
                  <label className="text-xs font-bold text-slate-300 block mb-1">
                    {t.passwordPlaceholder}
                  </label>
                  <input
                    type="password"
                    required
                    autoComplete="off"
                    value={password}
                    onChange={(e) => setPassword(e.target.value)}
                    placeholder="Enter your password"
                    data-testid="input-password"
                    className="w-full bg-slate-800 border border-slate-700 rounded-xl px-4 py-2.5 text-white text-sm font-semibold focus:outline-none focus:border-emerald-500"
                  />
                </div>

                {errorMsg && (
                  <div className="p-2.5 bg-red-950/60 border border-red-700 text-red-300 text-xs rounded-xl">
                    {errorMsg}
                  </div>
                )}

                <button
                  type="submit"
                  data-testid="btn-login-submit"
                  disabled={loading}
                  className={`w-full font-extrabold py-3 rounded-xl shadow-lg text-sm transition text-white ${
                    loginRole === "admin"
                      ? "bg-amber-600 hover:bg-amber-500 shadow-amber-900/40"
                      : loginRole === "public"
                      ? "bg-teal-600 hover:bg-teal-500 shadow-teal-900/40"
                      : "bg-emerald-600 hover:bg-emerald-500 shadow-emerald-900/40"
                  }`}
                >
                  {loading
                    ? "Authenticating..."
                    : `${t.btnSignIn} as ${
                        loginRole === "admin"
                          ? "Admin"
                          : loginRole === "public"
                          ? "Citizen"
                          : "Recycler"
                      }`}
                </button>
              </form>
            )}
          </div>

          {/* Note on Collector Mobile App Separation */}
          <div className="p-3 bg-slate-950 rounded-2xl border border-slate-800/80 text-[11px] text-slate-400 flex items-start gap-2.5">
            <Smartphone className="w-4 h-4 text-emerald-400 flex-shrink-0 mt-0.5" />
            <div>
              <strong className="text-slate-300">
                Are you an informal scrap collector (<em>kabadiwala</em>)?
              </strong>
              <p className="mt-0.5 leading-relaxed">
                Collectors do not use this web portal. Collectors use our specialized{" "}
                <strong>Flutter Android Mobile App</strong> featuring Devanagari voice guidance,
                offline Drift SQLite, and on-device AI scrap valuation.
              </p>
            </div>
          </div>
        </div>
      </main>
    </div>
  );
}
