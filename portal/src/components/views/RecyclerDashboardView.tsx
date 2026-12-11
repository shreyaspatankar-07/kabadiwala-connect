"use client";

import React, { useState, useEffect, useCallback } from "react";
import { useLanguage } from "../../context/LanguageContext";
import { useAuth } from "../../context/AuthContext";
import {
  mockDashboardMetrics,
  mockRecyclerProfile,
  fetchPriceBoardApi,
  fetchRecyclerRateCardApi,
  fetchSettledLotsApi,
} from "../../lib/api";
import { formatEnumLabel } from "../../lib/i18n";
import { useRealtimeSync } from "../../lib/useRealtimeSync";
import { PriceBoardItem } from "../../lib/types";
import { Weight, IndianRupee, Clock, ArrowUpRight, CheckCircle2, TrendingUp } from "lucide-react";

export function RecyclerDashboardView() {
  const { t } = useLanguage();
  const { user } = useAuth();
  const metrics = mockDashboardMetrics;
  const [liveRates, setLiveRates] = useState<PriceBoardItem[]>([]);
  const [rateCardMeta, setRateCardMeta] = useState<{
    recyclerName: string;
    authorizationNumber: string;
    authorizationValidTill: string;
    materialsAccepted: string[];
    offeredRates: Record<string, number>;
  } | null>(null);
  const [pendingPaymentsCount, setPendingPaymentsCount] = useState<number>(
    metrics.pendingPaymentsCount
  );

  const loadLiveRates = useCallback(async () => {
    try {
      const card = await fetchRecyclerRateCardApi(user?.recyclerId);
      if (card) {
        setRateCardMeta({
          recyclerName: card.recycler_name,
          authorizationNumber: card.authorization_number,
          authorizationValidTill: card.authorization_valid_till,
          materialsAccepted: card.materials_accepted || [],
          offeredRates: card.offered_rates || {},
        });
        return;
      }
      const board = await fetchPriceBoardApi("Mumbai");
      if (board && board.length > 0) {
        setLiveRates(board);
      }
    } catch (err) {
      console.warn("RecyclerDashboardView failed to fetch live rates:", err);
    }
  }, [user?.recyclerId]);

  const loadPendingCount = useCallback(async () => {
    try {
      const allLots = await fetchSettledLotsApi("all");
      const pending = allLots.filter(
        (r) =>
          r.recyclerConfirmed !== false &&
          r.collectorConfirmed === false &&
          r.paymentStatus !== "disputed"
      );
      setPendingPaymentsCount(pending.length);
    } catch {}
  }, []);

  useEffect(() => {
    loadLiveRates();
    loadPendingCount();
  }, [loadLiveRates, loadPendingCount]);

  useRealtimeSync({
    tables: ["prices", "transactions"],
    onPricesChange: () => {
      loadLiveRates();
    },
    onTransactionsChange: () => {
      loadPendingCount();
    },
  });

  const displayAuthNumber =
    rateCardMeta?.authorizationNumber ||
    user?.authorizationNumber ||
    mockRecyclerProfile.authorizationNumber;
  const displayValidTill =
    rateCardMeta?.authorizationValidTill || mockRecyclerProfile.authorizationValidTill;
  const displayName =
    rateCardMeta?.recyclerName || user?.name || mockRecyclerProfile.name;

  return (
    <div className="space-y-6">
      {/* Header Banner */}
      <div className="bg-gradient-to-r from-emerald-900 via-slate-900 to-slate-900 rounded-2xl p-6 border border-emerald-800/40 text-white shadow-xl">
        <div className="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-4">
          <div>
            <div className="flex items-center space-x-2">
              <span className="px-2.5 py-0.5 rounded-full text-xs font-bold bg-emerald-500/20 text-emerald-300 border border-emerald-500/40">
                {displayAuthNumber}
              </span>
              <span className="text-xs text-slate-400">
                {t.validTill} {displayValidTill}
              </span>
            </div>
            <h1 className="text-2xl font-black mt-1 text-white">
              {displayName}
            </h1>
            <p className="text-xs text-emerald-300/80 mt-1">
              {t.recyclerAuthTagline}
            </p>
          </div>
          <div className="flex items-center space-x-2 bg-emerald-950/80 px-4 py-2 rounded-xl border border-emerald-700/60">
            <CheckCircle2 className="w-5 h-5 text-emerald-400" />
            <div>
              <p className="text-[10px] uppercase font-bold text-emerald-400">{t.eprStatus}</p>
              <p className="text-sm font-extrabold text-white">{t.eprCompliant}</p>
            </div>
          </div>
        </div>
      </div>

      {/* 4 Summary Stat Cards */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        {/* Total Volume */}
        <div className="bg-slate-900 border border-slate-800 rounded-2xl p-5 shadow-lg">
          <div className="flex justify-between items-start">
            <span className="text-xs font-bold text-slate-400 uppercase tracking-wider">
              {t.statTotalVolume}
            </span>
            <div className="p-2 rounded-xl bg-emerald-500/10 text-emerald-400">
              <Weight className="w-5 h-5" />
            </div>
          </div>
          <div className="mt-4">
            <h3 className="text-3xl font-black text-white">
              {(metrics.totalVolumeMonthKg / 1000).toFixed(1)}{" "}
              <span className="text-lg font-bold text-emerald-400">{t.unitMt}</span>
            </h3>
            <p className="text-xs text-slate-400 mt-1 flex items-center">
              <TrendingUp className="w-3.5 h-3.5 text-emerald-400 mr-1" />
              <span>{metrics.totalVolumeMonthKg.toLocaleString()} {t.kgCollected}</span>
            </p>
          </div>
        </div>

        {/* Total Spend */}
        <div className="bg-slate-900 border border-slate-800 rounded-2xl p-5 shadow-lg">
          <div className="flex justify-between items-start">
            <span className="text-xs font-bold text-slate-400 uppercase tracking-wider">
              {t.statTotalSpend}
            </span>
            <div className="p-2 rounded-xl bg-emerald-500/10 text-emerald-400">
              <IndianRupee className="w-5 h-5" />
            </div>
          </div>
          <div className="mt-4">
            <h3 className="text-3xl font-black text-white">
              ₹{(metrics.totalSpendMonth / 100000).toFixed(2)}{" "}
              <span className="text-lg font-bold text-emerald-400">{t.unitLakh}</span>
            </h3>
            <p className="text-xs text-slate-400 mt-1">
              {t.payoutSubtitle}
            </p>
          </div>
        </div>

        {/* Pending Payments */}
        <div className="bg-slate-900 border border-slate-800 rounded-2xl p-5 shadow-lg">
          <div className="flex justify-between items-start">
            <span className="text-xs font-bold text-slate-400 uppercase tracking-wider">
              {t.statPendingPayments}
            </span>
            <div className="p-2 rounded-xl bg-amber-500/10 text-amber-400">
              <Clock className="w-5 h-5" />
            </div>
          </div>
          <div className="mt-4">
            <h3 className="text-3xl font-black text-amber-400">
              {pendingPaymentsCount}{" "}
              <span className="text-sm font-semibold text-slate-400">{t.unitLots}</span>
            </h3>
            <p className="text-xs text-amber-400/80 mt-1">
              {t.pendingCashSubtitle}
            </p>
          </div>
        </div>

        {/* Active Incoming Matches */}
        <div className="bg-slate-900 border border-slate-800 rounded-2xl p-5 shadow-lg">
          <div className="flex justify-between items-start">
            <span className="text-xs font-bold text-slate-400 uppercase tracking-wider">
              {t.statActiveMatches}
            </span>
            <div className="p-2 rounded-xl bg-blue-500/10 text-blue-400">
              <ArrowUpRight className="w-5 h-5" />
            </div>
          </div>
          <div className="mt-4">
            <h3 className="text-3xl font-black text-blue-400">
              {metrics.activeMatchesCount}{" "}
              <span className="text-sm font-semibold text-slate-400">{t.unitAvailable}</span>
            </h3>
            <p className="text-xs text-blue-400/80 mt-1">
              {t.nearbyLotsSubtitle}
            </p>
          </div>
        </div>
      </div>

      {/* Category Volumes & Average Rates Card */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        {/* Category Volume Breakdown */}
        <div className="bg-slate-900 border border-slate-800 rounded-2xl p-6 shadow-xl">
          <h3 className="text-base font-extrabold text-white mb-4 flex items-center justify-between">
            <span>{t.intakeByCategoryHeading}</span>
            <span className="text-xs font-semibold text-emerald-400 bg-emerald-950/80 px-2 py-1 rounded-lg border border-emerald-800/60">
              {t.monthlyIntakeBadge}
            </span>
          </h3>
          <div className="space-y-3">
            {Object.entries(metrics.categoryVolumes).map(([cat, vol]) => {
              const maxVol = 5000;
              const pct = Math.min(100, (vol / maxVol) * 100);
              return (
                <div key={cat} className="space-y-1">
                  <div className="flex justify-between text-xs font-bold text-slate-300">
                    <span>{formatEnumLabel(cat, t as unknown as Record<string, string>)}</span>
                    <span className="text-white">{vol.toLocaleString()} kg</span>
                  </div>
                  <div className="w-full bg-slate-800 rounded-full h-2.5 overflow-hidden">
                    <div
                      className="bg-emerald-500 h-2.5 rounded-full transition-all duration-500"
                      style={{ width: `${pct}%` }}
                    ></div>
                  </div>
                </div>
              );
            })}
          </div>
        </div>

        {/* Offered Category Rates Card */}
        <div className="bg-slate-900 border border-slate-800 rounded-2xl p-6 shadow-xl">
          <h3 className="text-base font-extrabold text-white mb-4 flex items-center justify-between">
            <span>{t.currentOfferedRatesHeading}</span>
            <span className="text-xs text-emerald-400">{t.liveSyncedRateCard}</span>
          </h3>
          <div className="grid grid-cols-2 sm:grid-cols-3 gap-3">
            {(rateCardMeta &&
            (rateCardMeta.materialsAccepted.length > 0 ||
              Object.keys(rateCardMeta.offeredRates).length > 0)
              ? Array.from(
                  new Set([
                    ...rateCardMeta.materialsAccepted,
                    ...Object.keys(rateCardMeta.offeredRates),
                  ])
                ).map((cat) => ({
                  cat,
                  rate:
                    rateCardMeta.offeredRates[cat] ??
                    mockRecyclerProfile.offeredRates[cat as keyof typeof mockRecyclerProfile.offeredRates] ??
                    0,
                }))
              : liveRates.length > 0
              ? liveRates.map((item) => ({
                  cat: item.category,
                  rate: item.recyclerOfferedPrice || item.buyingPrice,
                }))
              : Object.entries(mockRecyclerProfile.offeredRates).map(([cat, rate]) => ({
                  cat,
                  rate,
                }))
            ).map(({ cat, rate }) => (
              <div
                key={cat}
                className="bg-slate-800/80 border border-slate-700/80 rounded-xl p-3 text-center"
              >
                <p className="text-[11px] font-bold text-slate-400 truncate">
                  {formatEnumLabel(cat, t as unknown as Record<string, string>)}
                </p>
                <p className="text-lg font-black text-emerald-400 mt-1">₹{rate}</p>
                <p className="text-[10px] text-slate-500">{t.unitPerKg}</p>
              </div>
            ))}
          </div>
        </div>
      </div>
    </div>
  );
}
