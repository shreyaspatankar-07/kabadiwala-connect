"use client";

import React, { createContext, useContext, useState, useEffect, useCallback } from "react";
import { useRouter } from "next/navigation";
import { UserRole, UserSession } from "../lib/types";
import {
  SESSION_KEY,
  INTENDED_PATH_KEY,
  purgeAuthStorage,
  markLoggedOut,
  isMarkedLoggedOut,
  clearLoggedOutMark,
} from "../lib/authStorage";
import { authFetch, readAuthError, AuthRequestError } from "../lib/api";
import { deriveDisplayName } from "../lib/displayName";
export type { UserRole, UserSession } from "../lib/types";

interface AuthContextType {
  user: UserSession | null;
  isHydrated: boolean;
  sessionExpiredMessage: string | null;
  clearSessionExpiredMessage: () => void;
  login: (
    email: string,
    role: UserRole,
    password?: string,
    customUser?: Partial<UserSession>,
    options?: { demo?: boolean }
  ) => Promise<void>;
  register: (
    name: string,
    email: string,
    password: string,
    phone: string,
    address: string
  ) => Promise<boolean>;
  /** Full session purge. Resets memory state, wipes storage/cookies and redirects to /login. */
  logout: (redirectTo?: string) => void;
  switchRole: (role: UserRole) => void;
}

const defaultPublicUser: UserSession = {
  id: "PUB-01",
  email: "citizen@mumbai.gov.in",
  name: "Sunita Sharma (Citizen)",
  role: "public",
  phone: "+91 98765 43210",
  address: "Bandra West, Mumbai",
  isVerified: true,
};
const defaultRecyclerUser: UserSession = {
  id: "REC-A",
  email: "recycler-a@kabadiwaconnect.xyz",
  name: "Authorized Recycler A",
  role: "recycler",
  recyclerId: "REC-A",
  authorizationNumber: "MPCB/EPR/2024/REC-A01",
  isVerified: true,
};

const defaultAdminUser: UserSession = {
  id: "ADM-01",
  email: "admin@kabadiwalaconnect.xyz",
  name: "CPCB EPR Compliance Officer",
  role: "admin",
  isVerified: true,
};

const AuthContext = createContext<AuthContextType | undefined>(undefined);

export function AuthProvider({ children }: { children: React.ReactNode }) {
  const router = useRouter();
  // Start logged OUT by default so user always sees the role selection & login screen first
  const [user, setUser] = useState<UserSession | null>(null);
  const [isHydrated, setIsHydrated] = useState<boolean>(false);
  const [sessionExpiredMessage, setSessionExpiredMessage] = useState<string | null>(null);

  useEffect(() => {
    // Never resurrect a session after an explicit logout: the sentinel wins over
    // any session blob that a previous tab or a stale write left in storage.
    if (isMarkedLoggedOut()) {
      purgeAuthStorage();
      setUser(null);
      setIsHydrated(true);
    } else {
      let restored: UserSession | null = null;
      try {
        const saved = localStorage.getItem(SESSION_KEY);
        if (saved) restored = JSON.parse(saved) as UserSession;
      } catch {
        restored = null;
      }
      if (restored && restored.role) {
        setUser(restored);
      } else {
        // Corrupt or partial blob — drop it rather than render a half session.
        purgeAuthStorage();
        setUser(null);
      }
      setIsHydrated(true);
    }

    const handleSessionExpired = () => {
      purgeAuthStorage();
      setUser(null);
      setSessionExpiredMessage("Session expired — please sign in again");
      router.replace("/login");
    };
    window.addEventListener("kc:session-expired", handleSessionExpired);
    return () => window.removeEventListener("kc:session-expired", handleSessionExpired);
  }, [router]);

  const clearSessionExpiredMessage = () => setSessionExpiredMessage(null);

  const login = async (
    email: string,
    role: UserRole,
    password?: string,
    customUser?: Partial<UserSession>,
    options?: { demo?: boolean }
  ): Promise<void> => {
    const cleanEmail = email.trim().toLowerCase();

    let effectiveRole: UserRole = role;
    if (cleanEmail.includes("admin") || cleanEmail === "admin@kabadiwala.in") {
      effectiveRole = "admin";
    } else if (cleanEmail.includes("citizen") || cleanEmail.includes("public")) {
      effectiveRole = "public";
    }

    // A canned demo identity is allowed ONLY when the user clicked a demo button.
    const isDemo = options?.demo === true;

    let token: string | undefined;
    let backendRecyclerId: string | undefined;
    let backendName: string | undefined;
    let backendEmail: string | undefined;
    if (password) {
      // 7s hard timeout: the button must never sit on "Authenticating..." for a
      // cold Render start. A failure surfaces as a clear error message.
      const res = await authFetch("/auth/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: cleanEmail, password }),
      });
      if (!res.ok) {
        throw new AuthRequestError(await readAuthError(res), res.status);
      }
      const data = await res.json();
      token = data.access_token;
      backendRecyclerId = data.recycler_id || undefined;
      backendName = (data.name || "").trim() || undefined;
      backendEmail = (data.email || "").trim().toLowerCase() || undefined;
    }

    // Real identity first: backend name -> typed name -> name derived from the
    // email prefix. Never a hardcoded demo person.
    const realEmail = cleanEmail || backendEmail || "";
    const realName =
      backendName ||
      (customUser?.name ? String(customUser.name).trim() : "") ||
      deriveDisplayName(realEmail);

    let newUser: UserSession;
    if (effectiveRole === "admin") {
      newUser = {
        ...defaultAdminUser,
        email: realEmail || "admin@kabadiwala.in",
        name: backendName || customUser?.name || defaultAdminUser.name,
        token,
        ...customUser,
      };
    } else if (effectiveRole === "public") {
      newUser = isDemo
        ? { ...defaultPublicUser, token, ...customUser }
        : {
            id: `PUB-${Date.now().toString().slice(-4)}`,
            email: realEmail,
            name: realName,
            role: "public",
            phone: customUser?.phone,
            address: customUser?.address,
            token,
            isVerified: true,
            ...customUser,
          };
    } else {
      const inferredRecyclerId =
        backendRecyclerId ||
        (cleanEmail.includes("recycler-b")
          ? "REC-B"
          : cleanEmail.includes("recycler-c")
          ? "REC-C"
          : "REC-A");
      const inferredName =
        backendName ||
        (inferredRecyclerId === "REC-B"
          ? "Authorized Recycler B"
          : inferredRecyclerId === "REC-C"
          ? "Authorized Recycler C"
          : "Authorized Recycler A");
      const inferredAuth =
        inferredRecyclerId === "REC-B"
          ? "MPCB/EPR/2024/REC-B02"
          : inferredRecyclerId === "REC-C"
          ? "MPCB/EPR/2024/REC-C03"
          : "MPCB/EPR/2024/REC-A01";
      newUser = {
        ...defaultRecyclerUser,
        id: inferredRecyclerId,
        recyclerId: inferredRecyclerId,
        name: inferredName,
        authorizationNumber: inferredAuth,
        email: realEmail || "recycler-a@kabadiwaconnect.xyz",
        token,
        ...customUser,
      };
    }

    // A partial override must never blank out the real identity we just resolved.
    if (!newUser.name || !newUser.name.trim()) newUser.name = realName;
    if (!newUser.email || !newUser.email.trim()) newUser.email = realEmail;

    clearLoggedOutMark();
    setUser(newUser);
    setSessionExpiredMessage(null);
    localStorage.setItem(SESSION_KEY, JSON.stringify(newUser));
  };

  const register = async (
    name: string,
    email: string,
    password: string,
    phone: string,
    address: string
  ): Promise<boolean> => {
    const cleanEmail = email.trim().toLowerCase();
    const cleanName = name.trim() || deriveDisplayName(cleanEmail);

    const res = await authFetch("/auth/register", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        name: cleanName,
        email: cleanEmail,
        password,
        phone,
        address,
        role: "public",
      }),
    });

    if (!res.ok) {
      throw new AuthRequestError(await readAuthError(res), res.status);
    }

    const data = await res.json().catch(() => ({}));
    const newUser: UserSession = {
      id: `PUB-${Date.now().toString().slice(-4)}`,
      email: (data.email || "").trim().toLowerCase() || cleanEmail,
      name: (data.name || "").trim() || cleanName,
      role: "public",
      phone,
      address,
      token: data.access_token,
      isVerified: true,
    };

    clearLoggedOutMark();
    setUser(newUser);
    setSessionExpiredMessage(null);
    localStorage.setItem(SESSION_KEY, JSON.stringify(newUser));
    return true;
  };

  /**
   * Full logout: purge every session artefact (memory + localStorage +
   * sessionStorage + cookies), leave a sentinel so hydration cannot restore a
   * demo/default user, then hard-navigate to the login route.
   */
  const logout = useCallback(
    (redirectTo: string = "/login") => {
      markLoggedOut();
      purgeAuthStorage();
      // Belt and braces: the session blob is the only key the UI reads, so drop it
      // explicitly even if a future pattern change stops matching it.
      try {
        window.localStorage.removeItem(SESSION_KEY);
        window.sessionStorage.removeItem(INTENDED_PATH_KEY);
      } catch {
        /* ignore */
      }
      setUser(null);
      setSessionExpiredMessage(null);
      router.replace(redirectTo);
    },
    [router]
  );

  const switchRole = (role: UserRole) => {
    // Demo-role switching must not leak the canned citizen identity: only the
    // explicit "1-Click Citizen Demo" button (runDemoLogin) may use it.
    let newUser = defaultRecyclerUser;
    if (role === "admin") newUser = defaultAdminUser;
    if (role === "public") {
      newUser = {
        ...defaultPublicUser,
        id: "PUB-DEMO",
        name: "Citizen User",
      };
    }

    clearLoggedOutMark();
    setUser(newUser);
    setSessionExpiredMessage(null);
    localStorage.setItem(SESSION_KEY, JSON.stringify(newUser));
  };

  return (
    <AuthContext.Provider
      value={{
        user,
        isHydrated,
        sessionExpiredMessage,
        clearSessionExpiredMessage,
        login,
        register,
        logout,
        switchRole,
      }}
    >
      {children}
    </AuthContext.Provider>
  );
}

export function useAuth() {
  const ctx = useContext(AuthContext);
  if (!ctx) {
    throw new Error("useAuth must be used within AuthProvider");
  }
  return ctx;
}
