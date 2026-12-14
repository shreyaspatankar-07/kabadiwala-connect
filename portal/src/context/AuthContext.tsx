"use client";

import React, { createContext, useContext, useState, useEffect } from "react";
import { UserRole, UserSession } from "../lib/types";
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
  logout: () => void;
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
  // Start logged OUT by default so user always sees the role selection & login screen first
  const [user, setUser] = useState<UserSession | null>(null);
  const [isHydrated, setIsHydrated] = useState<boolean>(false);
  const [sessionExpiredMessage, setSessionExpiredMessage] = useState<string | null>(null);

  useEffect(() => {
    const saved = localStorage.getItem("kc_portal_session");
    if (saved) {
      try {
        setUser(JSON.parse(saved));
      } catch {
        setUser(null);
      }
    }
    setIsHydrated(true);

    const handleSessionExpired = () => {
      setUser(null);
      localStorage.removeItem("kc_portal_session");
      setSessionExpiredMessage("Session expired — please sign in again");
    };
    window.addEventListener("kc:session-expired", handleSessionExpired);
    return () => window.removeEventListener("kc:session-expired", handleSessionExpired);
  }, []);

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

    setUser(newUser);
    setSessionExpiredMessage(null);
    localStorage.setItem("kc_portal_session", JSON.stringify(newUser));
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

      setUser(newUser);
      localStorage.setItem("kc_portal_session", JSON.stringify(newUser));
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

      setUser(newUser);
      localStorage.setItem("kc_portal_session", JSON.stringify(newUser));
      return true;
    }
  };

  const logout = () => {
    setUser(null);
    setSessionExpiredMessage(null);
    localStorage.removeItem("kc_portal_session");
    if (typeof window !== "undefined") {
      sessionStorage.removeItem("kc_intended_path");
    }
  };

  const switchRole = (role: UserRole) => {
    let newUser = defaultRecyclerUser;
    if (role === "admin") newUser = defaultAdminUser;
    if (role === "public") newUser = defaultPublicUser;

    setUser(newUser);
    setSessionExpiredMessage(null);
    localStorage.setItem("kc_portal_session", JSON.stringify(newUser));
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
