"use client";

import React, { createContext, useContext, useCallback } from "react";
import { useRouter } from "next/navigation";
import { useAuth } from "./AuthContext";
import { useLanguage } from "./LanguageContext";
import { UserRole } from "../lib/types";
import { INTENDED_PATH_KEY } from "../lib/authStorage";

interface PortalContextType {
  getDefaultRouteForRole: (role: UserRole) => string;
  navigateAfterLogin: (role: UserRole, explicitNext?: string | null) => void;
  consumeIntendedPath: () => string | null;
}

const PortalContext = createContext<PortalContextType | undefined>(undefined);

export function PortalProvider({ children }: { children: React.ReactNode }) {
  const router = useRouter();
  useAuth();
  useLanguage();

  const getDefaultRouteForRole = useCallback((role: UserRole): string => {
    if (role === "admin") return "/admin";
    if (role === "public") return "/citizen/dashboard";
    return "/recycler/dashboard";
  }, []);

  const consumeIntendedPath = useCallback((): string | null => {
    if (typeof window === "undefined") return null;
    const saved = sessionStorage.getItem(INTENDED_PATH_KEY);
    if (saved) {
      sessionStorage.removeItem(INTENDED_PATH_KEY);
      return saved;
    }
    return null;
  }, []);

  const navigateAfterLogin = useCallback(
    (role: UserRole, explicitNext?: string | null) => {
      const stored = consumeIntendedPath();
      const target = explicitNext || stored || getDefaultRouteForRole(role);
      router.push(target);
    },
    [consumeIntendedPath, getDefaultRouteForRole, router]
  );

  return (
    <PortalContext.Provider
      value={{
        getDefaultRouteForRole,
        navigateAfterLogin,
        consumeIntendedPath,
      }}
    >
      {children}
    </PortalContext.Provider>
  );
}

export function usePortal() {
  const ctx = useContext(PortalContext);
  if (!ctx) {
    throw new Error("usePortal must be used within PortalProvider");
  }
  return ctx;
}
