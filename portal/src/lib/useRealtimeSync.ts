"use client";

import { useEffect, useRef } from "react";
import type { RealtimePostgresChangesPayload } from "@supabase/supabase-js";
import { supabase } from "./supabaseClient";

export type SyncTable =
  | "prices"
  | "pickup_requests"
  | "transactions"
  | "traceability";

const DEFAULT_TABLES: SyncTable[] = [
  "prices",
  "pickup_requests",
  "transactions",
  "traceability",
];

export interface UseRealtimeSyncOptions {
  tables?: SyncTable[];
  enabled?: boolean;
  onAnyChange?: (
    table: SyncTable,
    payload: RealtimePostgresChangesPayload<Record<string, unknown>>
  ) => void;
  onPricesChange?: (
    payload: RealtimePostgresChangesPayload<Record<string, unknown>>
  ) => void;
  onPickupRequestsChange?: (
    payload: RealtimePostgresChangesPayload<Record<string, unknown>>
  ) => void;
  onTransactionsChange?: (
    payload: RealtimePostgresChangesPayload<Record<string, unknown>>
  ) => void;
  onTraceabilityChange?: (
    payload: RealtimePostgresChangesPayload<Record<string, unknown>>
  ) => void;
}

/**
 * Subscribe to Supabase Realtime postgres_changes across core portal tables.
 * Uses a ref for callbacks so callers do not trigger reconnects on re-renders.
 */
export function useRealtimeSync(options: UseRealtimeSyncOptions): void {
  const { tables = DEFAULT_TABLES, enabled = true } = options;
  const callbacksRef = useRef(options);
  callbacksRef.current = options;

  const tablesKey = tables.join(",");

  useEffect(() => {
    if (!enabled || !supabase) {
      return;
    }

    const activeTables = tablesKey
      .split(",")
      .filter(Boolean) as SyncTable[];
    if (activeTables.length === 0) {
      return;
    }

    const channelName = `portal-sync-${tablesKey}-${Math.random()
      .toString(36)
      .slice(2, 8)}`;
    const channel = supabase.channel(channelName);

    for (const table of activeTables) {
      channel.on(
        "postgres_changes",
        { event: "*", schema: "public", table },
        (payload: RealtimePostgresChangesPayload<Record<string, unknown>>) => {
          const current = callbacksRef.current;
          current.onAnyChange?.(table, payload);
          if (table === "prices") current.onPricesChange?.(payload);
          if (table === "pickup_requests") current.onPickupRequestsChange?.(payload);
          if (table === "transactions") current.onTransactionsChange?.(payload);
          if (table === "traceability") current.onTraceabilityChange?.(payload);
        }
      );
    }

    channel.subscribe();

    return () => {
      supabase?.removeChannel(channel);
    };
  }, [enabled, tablesKey]);
}
