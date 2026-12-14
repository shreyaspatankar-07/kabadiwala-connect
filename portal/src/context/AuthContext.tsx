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
export type { UserRole, UserSession } from "../lib/types";

interface AuthContextType {
  user: UserSession | null;
  isHydrated: boolean;
  sessionExpiredMessage: string | null;
  clearSessionExpiredMessage: () => void;
  login: (email: string, role: UserRole, password?: string, customUser?: Partial<UserSession>) => Promise<void>;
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
  name: "EPR Compliance Admin Officer",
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
    customUser?: Partial<UserSession>
  ): Promise<void> => {
    const cleanEmail = email.trim().toLowerCase();

    let effectiveRole: UserRole = role;
    if (cleanEmail.includes("admin") || cleanEmail === "admin@jnarddc.gov.in") {
      effectiveRole = "admin";
    } else if (cleanEmail.includes("citizen") || cleanEmail.includes("public")) {
      effectiveRole = "public";
    }

    let token: string | undefined;
    let backendRecyclerId: string | undefined;
    let backendName: string | undefined;
    if (password) {
      try {
        const apiBase = process.env.NEXT_PUBLIC_API_URL || "http://localhost:8000/api/v1";
        const res = await fetch(`${apiBase}/auth/login`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ email: cleanEmail, password }),
        });
        if (res.ok) {
          const data = await res.json();
          token = data.access_token;
          backendRecyclerId = data.recycler_id || undefined;
          backendName = data.name || undefined;
        }
      } catch {
        // Fallback to local offline session gracefully
      }
    }

    let newUser: UserSession;
    if (effectiveRole === "admin") {
      newUser = { ...defaultAdminUser, email: cleanEmail || "admin@jnarddc.gov.in", token, ...customUser };
    } else if (effectiveRole === "public") {
      newUser = { ...defaultPublicUser, email: cleanEmail || "citizen@mumbai.gov.in", token, ...customUser };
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
        email: cleanEmail || "recycler-a@kabadiwaconnect.xyz",
        token,
        ...customUser,
      };
    }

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
    try {
      const apiBase = process.env.NEXT_PUBLIC_API_URL || "http://localhost:8000/api/v1";
      const res = await fetch(`${apiBase}/auth/register`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          name,
          email,
          password,
          phone,
          address,
          role: "public",
        }),
      });

      const data = await res.json().catch(() => ({}));
      const newUser: UserSession = {
        id: `PUB-${Date.now().toString().slice(-4)}`,
        email,
        name: name || "Verified Citizen",
        role: "public",
        phone,
        address,
        token: data.access_token,
        isVerified: true,
      };

      clearLoggedOutMark();
      setUser(newUser);
      localStorage.setItem(SESSION_KEY, JSON.stringify(newUser));
      return true;
    } catch {
      const newUser: UserSession = {
        id: `PUB-${Date.now().toString().slice(-4)}`,
        email,
        name: name || "Verified Citizen",
        role: "public",
        phone,
        address,
        isVerified: true,
      };

      clearLoggedOutMark();
      setUser(newUser);
      localStorage.setItem(SESSION_KEY, JSON.stringify(newUser));
      return true;
    }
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
      setUser(null);
      setSessionExpiredMessage(null);
      // Drop any "come back here after login" hint so the next login is clean.
      try {
        window.sessionStorage.removeItem(INTENDED_PATH_KEY);
      } catch {
        /* ignore */
      }
      router.replace(redirectTo);
    },
    [router]
  );

  const switchRole = (role: UserRole) => {
    let newUser = defaultRecyclerUser;
    if (role === "admin") newUser = defaultAdminUser;
    if (role === "public") newUser = defaultPublicUser;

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
