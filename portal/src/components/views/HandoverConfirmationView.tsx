"use client";

import React, { useState, useEffect, useCallback, useRef } from "react";
import { useAuth } from "../../context/AuthContext";
import { useLanguage } from "../../context/LanguageContext";
import {
  lookupHandoverByCode,
  confirmHandoverApi,
  fetchSettledLotsApi,
  HandoverLookupResult,
  mockHandoverRecords,
} from "../../lib/api";
import { formatEnumLabel } from "../../lib/i18n";
import { useRealtimeSync } from "../../lib/useRealtimeSync";
import { HandoverRecord } from "../../lib/types";
import {
  QrCode,
  AlertTriangle,
  CheckCircle2,
  Clock,
  Scale,
  IndianRupee,
  Receipt,
  FileCheck2,
  Upload,
  Loader2,
  XCircle,
  Search,
} from "lucide-react";

export function HandoverConfirmationView() {
  const { user } = useAuth();
  const { t } = useLanguage();
  const [handoverCode, setHandoverCode] = useState("");
  const [lookupResult, setLookupResult] = useState<HandoverLookupResult | null>(null);
  const [isLookingUp, setIsLookingUp] = useState(false);
  const [lookupError, setLookupError] = useState<string | null>(null);
  const [lookupAttempted, setLookupAttempted] = useState(false);

  // Form fields the recycler fills in
  const [measuredWeight, setMeasuredWeight] = useState("");
  const [finalPrice, setFinalPrice] = useState("");
  const [paymentMethod, setPaymentMethod] = useState<"cash_received" | "digital_paid">("cash_received");
  const [records, setRecords] = useState<HandoverRecord[]>(mockHandoverRecords);
  const [activeFilterTab, setActiveFilterTab] = useState<"double_confirmed" | "pending_collector">("double_confirmed");
  const [submittedRecord, setSubmittedRecord] = useState<HandoverRecord | null>(null);
  const [confirmSuccess, setConfirmSuccess] = useState<string | null>(null);
  const [confirmError, setConfirmError] = useState<string | null>(null);

  // Debounce timer ref for auto-lookup
  const debounceRef = useRef<NodeJS.Timeout | null>(null);

  // Derived values from lookup
  const estimatedWeight = lookupResult?.collector_weight_kg ?? 0;
  const category = lookupResult?.category ?? "";
  const lotId = lookupResult?.lot_id ?? "";
  const collectorId = lotId ? lotId.split("-").slice(0, 3).join("-") : "";
  const timestamp = lookupResult?.timestamp ?? "";

  const measuredNum = parseFloat(measuredWeight) || 0;
  const priceNum = parseFloat(finalPrice) || 0;

  // Weight mismatch calculation
  const mismatchPercent =
    estimatedWeight > 0
      ? (Math.abs(measuredNum - estimatedWeight) / estimatedWeight) * 100
      : 0;
  const isMismatchExceeded = mismatchPercent > 10.0;

  // Auto-lookup when code reaches 6 characters (debounced)
  const performLookup = useCallback(async (code: string) => {
    const trimmed = code.trim().replace(/\s+/g, "");
    if (trimmed.length < 4) {
      setLookupResult(null);
      setLookupError(null);
      setLookupAttempted(false);
      return;
    }

    setIsLookingUp(true);
    setLookupError(null);
    setLookupAttempted(true);

    const result = await lookupHandoverByCode(trimmed);

    if (result && result.is_valid) {
      setLookupResult(result);
      setLookupError(null);
      setMeasuredWeight(result.collector_weight_kg.toFixed(1));
      if (result.final_price && result.final_price > 0) {
        setFinalPrice(Math.round(result.final_price).toString());
      } else {
        const suggestedRate = result.category.includes("PCB")
          ? 420
          : result.category.includes("Batt")
          ? 140
          : result.category.includes("Cable") || result.category.includes("Wire")
          ? 680
          : 350;
        setFinalPrice(Math.round(result.collector_weight_kg * suggestedRate).toString());
      }
    } else if (result && !result.is_valid) {
      setLookupResult(null);
      setLookupError(
        `Integrity verification failed (${result.integrity_status}) for code "${trimmed}".`
      );
    } else {
      setLookupResult(null);
      setLookupError(
        `No handover record found for code "${trimmed}". Ensure the lot was synced from the collector's phone.`
      );
    }

    setIsLookingUp(false);
  }, []);

  // Trigger lookup when handoverCode changes
  useEffect(() => {
    if (debounceRef.current) clearTimeout(debounceRef.current);

    const trimmed = handoverCode.trim().replace(/\s+/g, "");
    if (trimmed.length >= 5) {
      debounceRef.current = setTimeout(() => performLookup(trimmed), 400);
    } else {
      setLookupResult(null);
      setLookupError(null);
      setLookupAttempted(false);
    }

    return () => {
      if (debounceRef.current) clearTimeout(debounceRef.current);
    };
  }, [handoverCode, performLookup]);

  const loadSettled = useCallback(async () => {
    try {
      const liveSettled = await fetchSettledLotsApi("all");
      if (liveSettled && liveSettled.length > 0) {
        setRecords(liveSettled);
      }
    } catch (err) {
      console.warn("Failed to load live settled lots:", err);
    }
  }, []);

  // Load live settled lots on mount
  useEffect(() => {
    loadSettled();
  }, [loadSettled]);

  // Live Realtime updates when traceability or transactions change
  useRealtimeSync({
    tables: ["traceability", "transactions"],
    onTraceabilityChange: () => {
      loadSettled();
    },
    onTransactionsChange: () => {
      loadSettled();
    },
  });

  const handleManualLookup = () => {
    performLookup(handoverCode);
  };

  const handleConfirm = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!lookupResult) return;

    setIsLookingUp(true);
    setConfirmError(null);
    setConfirmSuccess(null);

    try {
      await confirmHandoverApi({
        handoverRefNo: lookupResult.handover_ref_no,
        measuredWeightKg: measuredNum,
        finalPrice: priceNum,
        recyclerId: user?.recyclerId || "REC-ECO-01",
        paymentMode: paymentMethod,
      });
    } catch (err: any) {
      setIsLookingUp(false);
      setConfirmError(
        err?.message || t.confirmHandoverFailed
      );
      return;
    }

    setIsLookingUp(false);

    const newRecord: HandoverRecord = {
      handoverRefNo: lookupResult.handover_ref_no,
      lotId: lookupResult.lot_id,
      collectorRefId: collectorId || "KC-C-7821",
      category: category as any,
      collectorWeightKg: estimatedWeight,
      measuredWeightKg: measuredNum,
      weightMismatchPercent: parseFloat(mismatchPercent.toFixed(1)),
      finalPrice: priceNum,
      paymentMethod,
      paymentStatus: isMismatchExceeded ? "disputed" : paymentMethod,
      collectorConfirmed: true,
      recyclerConfirmed: !isMismatchExceeded,
      confirmedAt: new Date().toISOString(),
      recordHash:
        lookupResult.record_hash ||
        `hash-${Date.now()}-${Math.random().toString(36).substring(2, 8)}`,
      downstreamStatus: "received",
    };

    setRecords((prev) => [newRecord, ...prev]);
    setSubmittedRecord(newRecord);

    try {
      const refreshed = await fetchSettledLotsApi("all");
      if (refreshed && refreshed.length > 0) {
        setRecords(refreshed);
      }
    } catch (err) {
      console.warn("Re-fetch after confirm failed (local state still updated):", err);
    }

    const refNo = lookupResult.handover_ref_no;
    setConfirmSuccess(
      `Handover ${refNo} ${t.handoverConfirmedMsg}`
    );
    setTimeout(() => setConfirmSuccess(null), 6000);
    setHandoverCode("");
    setLookupResult(null);
    setLookupError(null);
    setLookupAttempted(false);
    setMeasuredWeight("");
    setFinalPrice("");
  };

  // Dedicated filters: Double Confirmed vs Pending Collector Confirmation
  const settledPaidRecords = records.filter(
    (r) => (r.collectorConfirmed !== false) && (r.recyclerConfirmed !== false) && r.paymentStatus !== "disputed"
  );
  const pendingCollectorRecords = records.filter(
    (r) => (r.recyclerConfirmed !== false) && (r.collectorConfirmed === false) && r.paymentStatus !== "disputed"
  );
  const displayedRecords =
    activeFilterTab === "double_confirmed" ? settledPaidRecords : pendingCollectorRecords;

  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-extrabold text-white">{t.navHandover}</h1>
        <p className="text-xs text-slate-400 mt-1">
          {t.handoverSubtitle}
        </p>
      </div>

      {confirmError && (
        <div className="bg-red-950/90 border border-red-600 text-red-200 px-4 py-3 rounded-xl flex items-center space-x-2 text-sm font-semibold">
          <XCircle className="w-5 h-5 text-red-400 flex-shrink-0" />
          <span>{confirmError}</span>
        </div>
      )}

      {/* Bug 1 fix: Success toast after handover confirmed */}
      {confirmSuccess && (
        <div className="bg-emerald-950/90 border border-emerald-600 text-emerald-200 px-4 py-3 rounded-xl flex items-center space-x-2 text-sm font-semibold animate-fade-in">
          <CheckCircle2 className="w-5 h-5 text-emerald-400 flex-shrink-0" />
          <span>{confirmSuccess}</span>
        </div>
      )}

      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
        {/* Left Form: Handover Entry & Verification */}
        <div className="lg:col-span-7 bg-slate-900 border border-slate-800 rounded-2xl p-6 shadow-xl space-y-6">
          <form onSubmit={handleConfirm} className="space-y-5">
            {/* 6-Char Code / QR Input */}
            <div className="space-y-2">
              <label className="text-xs font-bold text-slate-300 block">
                {t.qrOrCodePrompt}
              </label>
              <div className="flex gap-2">
                <div className="relative flex-1">
                  <QrCode className="w-5 h-5 text-emerald-400 absolute left-3 top-3" />
                  <input
                    type="text"
                    required
                    maxLength={10}
                    value={handoverCode}
                    onChange={(e) => setHandoverCode(e.target.value.toUpperCase())}
                    placeholder={t.handoverCodePlaceholder}
                    data-testid="input-handover-code"
                    className="w-full bg-slate-800 border border-slate-700 rounded-xl pl-10 pr-4 py-2.5 text-white font-mono font-bold tracking-widest uppercase focus:outline-none focus:border-emerald-500"
                  />
                  {isLookingUp && (
                    <Loader2 className="w-4 h-4 text-emerald-400 absolute right-3 top-3 animate-spin" />
                  )}
                </div>
                <button
                  type="button"
                  className="px-3 bg-slate-800 hover:bg-slate-700 border border-slate-700 text-slate-300 rounded-xl text-xs font-bold flex items-center gap-1"
                  title="Lookup by code"
                  onClick={handleManualLookup}
                >
                  <Search className="w-4 h-4 text-emerald-400" />
                  <span className="hidden sm:inline">{t.btnLookup}</span>
                </button>
                <button
                  type="button"
                  className="px-3 bg-slate-800 hover:bg-slate-700 border border-slate-700 text-slate-300 rounded-xl text-xs font-bold flex items-center gap-1"
                  title="Simulate QR File Scan"
                  onClick={() => {
                    setHandoverCode("H6-K9P2");
                  }}
                >
                  <Upload className="w-4 h-4 text-emerald-400" />
                  <span className="hidden sm:inline">{t.btnQrScan}</span>
                </button>
              </div>
            </div>

            {/* Lookup Status Messages */}
            {isLookingUp && (
              <div className="bg-blue-950/60 border border-blue-700/50 rounded-xl p-3 text-blue-300 text-xs flex items-center gap-2">
                <Loader2 className="w-4 h-4 animate-spin" />
                <span>{t.searchingHandover}</span>
              </div>
            )}

            {lookupError && !isLookingUp && (
              <div className="bg-red-950/60 border border-red-700/50 rounded-xl p-3 text-red-300 text-xs flex items-center gap-2">
                <XCircle className="w-4 h-4 flex-shrink-0" />
                <span>{lookupError}</span>
              </div>
            )}

            {lookupResult && !isLookingUp && (
              <div className="bg-emerald-950/60 border border-emerald-700/50 rounded-xl p-3 text-emerald-300 text-xs flex items-center gap-2">
                <CheckCircle2 className="w-4 h-4 flex-shrink-0" />
                <span>
                  Lot <strong>{lookupResult.lot_id}</strong> {t.lotFoundMsg}
                  {lookupResult.integrity_status === "tamper_free" && ` ${t.cryptographicIntegrityVerified}`}
                </span>
              </div>
            )}

            {/* Collector Estimated Details Summary — auto-populated from backend */}
            <div className="bg-slate-800/80 rounded-xl p-3 border border-slate-700/80 grid grid-cols-3 gap-2 text-center text-xs">
              <div>
                <span className="text-slate-400 block text-[10px] font-bold">{t.fieldCategory}</span>
                <span className="font-extrabold text-white">{category || "—"}</span>
              </div>
              <div>
                <span className="text-slate-400 block text-[10px] font-bold">{t.fieldEstWeight}</span>
                <span className="font-extrabold text-emerald-400">
                  {estimatedWeight > 0 ? `${estimatedWeight} kg` : "—"}
                </span>
              </div>
              <div>
                <span className="text-slate-400 block text-[10px] font-bold">{t.fieldLotId}</span>
                <span className="font-mono font-bold text-slate-300">{lotId || "—"}</span>
              </div>
            </div>

            {/* Timestamp & Integrity Row */}
            {lookupResult && (
              <div className="bg-slate-800/50 rounded-xl p-2 border border-slate-700/50 grid grid-cols-2 gap-2 text-center text-xs">
                <div>
                  <span className="text-slate-400 block text-[10px] font-bold">{t.fieldCreated}</span>
                  <span className="font-bold text-slate-300">
                    {timestamp ? new Date(timestamp).toLocaleString("en-IN", { dateStyle: "medium", timeStyle: "short" }) : "—"}
                  </span>
                </div>
                <div>
                  <span className="text-slate-400 block text-[10px] font-bold">{t.fieldIntegrity}</span>
                  <span className={`font-bold ${lookupResult.integrity_status === "tamper_free" ? "text-emerald-400" : "text-amber-400"}`}>
                    {lookupResult.integrity_status === "tamper_free" ? t.hmacVerified : lookupResult.integrity_status}
                  </span>
                </div>
              </div>
            )}

            {/* Measured Scale Weight & Final Price */}
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <div className="space-y-2">
                <label className="text-xs font-bold text-slate-300 block">
                  {t.measuredWeightLabel}
                </label>
                <div className="relative">
                  <Scale className="w-4 h-4 text-slate-400 absolute left-3 top-3" />
                  <input
                    type="number"
                    step="0.1"
                    required
                    value={measuredWeight}
                    onChange={(e) => setMeasuredWeight(e.target.value)}
                    data-testid="input-measured-weight"
                    disabled={!lookupResult}
                    className="w-full bg-slate-800 border border-slate-700 rounded-xl pl-9 pr-4 py-2.5 text-white font-bold focus:outline-none focus:border-emerald-500 disabled:opacity-40 disabled:cursor-not-allowed"
                  />
                </div>
              </div>

              <div className="space-y-2">
                <label className="text-xs font-bold text-slate-300 block">
                  {t.finalPriceLabel}
                </label>
                <div className="relative">
                  <IndianRupee className="w-4 h-4 text-slate-400 absolute left-3 top-3" />
                  <input
                    type="number"
                    required
                    value={finalPrice}
                    onChange={(e) => setFinalPrice(e.target.value)}
                    data-testid="input-final-price"
                    disabled={!lookupResult}
                    className="w-full bg-slate-800 border border-slate-700 rounded-xl pl-9 pr-4 py-2.5 text-white font-bold focus:outline-none focus:border-emerald-500 disabled:opacity-40 disabled:cursor-not-allowed"
                  />
                </div>
              </div>
            </div>

            {/* Weight Mismatch Warning Banner */}
            {lookupResult && isMismatchExceeded && (
              <div
                data-testid="weight-mismatch-warning"
                className="bg-red-950/90 border border-red-600/80 rounded-xl p-4 text-red-200 text-xs space-y-1 animate-pulse"
              >
                <div className="flex items-center space-x-2 font-bold text-sm text-red-400">
                  <AlertTriangle className="w-4 h-4 flex-shrink-0" />
                  <span>{t.weightMismatchHeading} ({mismatchPercent.toFixed(1)}%)</span>
                </div>
                <p>{t.weightMismatchWarning}</p>
              </div>
            )}

            {/* Payment Method */}
            <div className="space-y-2">
              <label className="text-xs font-bold text-slate-300 block">
                {t.paymentMethodLabel}
              </label>
              <div className="grid grid-cols-2 gap-3">
                <button
                  type="button"
                  onClick={() => setPaymentMethod("cash_received")}
                  className={`p-3 rounded-xl border text-xs font-bold flex items-center justify-center space-x-2 transition ${
                    paymentMethod === "cash_received"
                      ? "bg-emerald-600 text-white border-emerald-500 shadow-md"
                      : "bg-slate-800 text-slate-300 border-slate-700 hover:bg-slate-750"
                  }`}
                >
                  <IndianRupee className="w-4 h-4" />
                  <span>{t.payCashHandedOver} (रोख दिले)</span>
                </button>

                <button
                  type="button"
                  onClick={() => setPaymentMethod("digital_paid")}
                  className={`p-3 rounded-xl border text-xs font-bold flex items-center justify-center space-x-2 transition ${
                    paymentMethod === "digital_paid"
                      ? "bg-blue-600 text-white border-blue-500 shadow-md"
                      : "bg-slate-800 text-slate-300 border-slate-700 hover:bg-slate-750"
                  }`}
                >
                  <QrCode className="w-4 h-4" />
                  <span>{t.payUpi} (डिजिटल)</span>
                </button>
              </div>
            </div>

            {/* Submit Confirmation Button */}
            <button
              type="submit"
              disabled={!lookupResult}
              data-testid="btn-confirm-handover"
              className="w-full bg-emerald-600 hover:bg-emerald-500 disabled:bg-slate-700 disabled:cursor-not-allowed text-white font-extrabold py-3.5 rounded-xl shadow-lg shadow-emerald-900/50 flex items-center justify-center space-x-2 transition"
            >
              <CheckCircle2 className="w-5 h-5" />
              <span>{t.btnConfirmHandover}</span>
            </button>
          </form>
        </div>

        {/* Right Panel: Digital Confirmation Receipt */}
        <div className="lg:col-span-5 bg-slate-900 border border-slate-800 rounded-2xl p-6 shadow-xl flex flex-col justify-between">
          <div>
            <div className="flex items-center space-x-2 text-emerald-400 mb-4">
              <Receipt className="w-5 h-5" />
              <h3 className="font-extrabold text-white text-base">
                {t.traceabilityProofCard}
              </h3>
            </div>

            {submittedRecord ? (
              <div className="bg-slate-950 border border-slate-800 rounded-xl p-4 space-y-3 font-mono text-xs text-slate-300">
                <div className="flex justify-between border-b border-slate-800 pb-2">
                  <span className="text-slate-500">{t.labelRefNo}</span>
                  <span className="text-emerald-400 font-bold">{submittedRecord.handoverRefNo}</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">{t.labelLotId}</span>
                  <span className="text-white font-bold">{submittedRecord.lotId}</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">{t.labelCategory}</span>
                  <span className="text-white font-bold">{submittedRecord.category}</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">{t.labelCollectorWeight}</span>
                  <span className="text-slate-300">{submittedRecord.collectorWeightKg} kg</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">{t.labelScaleWeight}</span>
                  <span className="text-emerald-400 font-bold">{submittedRecord.measuredWeightKg} kg</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">{t.labelFinalPayout}</span>
                  <span className="text-emerald-400 font-bold">₹{submittedRecord.finalPrice.toLocaleString()}</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">{t.labelStatus}</span>
                  <span className="text-emerald-300 uppercase">{submittedRecord.paymentStatus}</span>
                </div>
                <div className="pt-2 border-t border-slate-800">
                  <span className="text-slate-500 block text-[10px]">{t.labelRecordHashChain}</span>
                  <span className="text-[10px] text-slate-400 break-all">{submittedRecord.recordHash}</span>
                </div>
              </div>
            ) : lookupResult ? (
              <div className="bg-slate-950 border border-emerald-900/50 rounded-xl p-4 space-y-3 font-mono text-xs text-slate-300">
                <div className="text-center mb-2">
                  <span className="text-emerald-400 text-[10px] font-bold uppercase tracking-wider">
                    {t.preVerificationHeading}
                  </span>
                </div>
                <div className="flex justify-between border-b border-slate-800 pb-2">
                  <span className="text-slate-500">{t.labelRefNo}</span>
                  <span className="text-emerald-400 font-bold">{lookupResult.handover_ref_no}</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">{t.labelLotId}</span>
                  <span className="text-white font-bold">{lookupResult.lot_id}</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">{t.labelCategory}</span>
                  <span className="text-white font-bold">{lookupResult.category}</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">{t.labelCollectorWeight}</span>
                  <span className="text-emerald-400 font-bold">{lookupResult.collector_weight_kg} kg</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">{t.labelCreated}</span>
                  <span className="text-slate-300">
                    {new Date(lookupResult.timestamp).toLocaleString("en-IN", { dateStyle: "medium", timeStyle: "short" })}
                  </span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">{t.labelIntegrity}</span>
                  <span className={`font-bold ${lookupResult.integrity_status === "tamper_free" ? "text-emerald-400" : "text-amber-400"}`}>
                    {lookupResult.integrity_status === "tamper_free" ? t.integrityVerifiedShort : lookupResult.integrity_status}
                  </span>
                </div>
                <div className="pt-2 border-t border-slate-800">
                  <span className="text-slate-500 block text-[10px]">{t.labelRecordHash}</span>
                  <span className="text-[10px] text-slate-400 break-all">{lookupResult.record_hash}</span>
                </div>
              </div>
            ) : (
              <div className="bg-slate-950/60 border border-dashed border-slate-800 rounded-xl p-8 text-center text-slate-500 space-y-2">
                <FileCheck2 className="w-8 h-8 mx-auto text-slate-600" />
                <p className="text-xs">
                  {lookupAttempted
                    ? t.noRecordFound
                    : t.enterHandoverCodeHint}
                </p>
              </div>
            )}
          </div>

          <div className="mt-6 pt-4 border-t border-slate-800 text-[11px] text-slate-500">
            {t.cpcbComplianceFooter}
          </div>
        </div>
      </div>

      {/* Dedicated Settled & Paid Transactions Table (Double Confirmation Required) */}
      <div className="bg-slate-900 border border-slate-800 rounded-2xl p-6 shadow-xl space-y-4">
        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2 border-b border-slate-800 pb-4">
          <div className="flex items-center space-x-3">
            <div className="p-2 rounded-lg bg-emerald-500/10 text-emerald-400 border border-emerald-500/20">
              <CheckCircle2 className="w-5 h-5" />
            </div>
            <div>
              <h2 className="text-lg font-bold text-white">{t.settledTransactionsHeading}</h2>
              <p className="text-xs text-slate-400">
                {t.settledTransactionsSubtitle}
              </p>
            </div>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={() => setActiveFilterTab("double_confirmed")}
              className={`text-xs font-bold px-3 py-1.5 rounded-full border transition ${
                activeFilterTab === "double_confirmed"
                  ? "bg-emerald-950 text-emerald-300 border-emerald-700"
                  : "bg-slate-800 text-slate-400 border-slate-700 hover:text-white"
              }`}
            >
              {t.tabDoubleConfirmed} ({settledPaidRecords.length})
            </button>
            <button
              type="button"
              onClick={() => setActiveFilterTab("pending_collector")}
              className={`text-xs font-bold px-3 py-1.5 rounded-full border transition ${
                activeFilterTab === "pending_collector"
                  ? "bg-amber-950 text-amber-300 border-amber-700"
                  : "bg-slate-800 text-slate-400 border-slate-700 hover:text-white"
              }`}
            >
              {t.tabPendingCollector} ({pendingCollectorRecords.length})
            </button>
          </div>
        </div>

        {displayedRecords.length === 0 ? (
          <div className="text-center py-10 text-slate-500 text-sm">
            {activeFilterTab === "double_confirmed"
              ? t.noSettledTransactions
              : t.noPendingCollectorTransactions}
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead className="bg-slate-950 text-slate-400 uppercase tracking-wider font-semibold border-b border-slate-800">
                <tr>
                  <th className="py-3 px-4">{t.colRefCode}</th>
                  <th className="py-3 px-4">{t.colLotCollector}</th>
                  <th className="py-3 px-4">{t.colCategory}</th>
                  <th className="py-3 px-4">{t.colScaleWeight}</th>
                  <th className="py-3 px-4">{t.colFinalPayout}</th>
                  <th className="py-3 px-4">{t.colConfirmationStatus}</th>
                  <th className="py-3 px-4">{t.colSettledAt}</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-800 text-slate-300 font-medium">
                {displayedRecords.map((r, i) => (
                  <tr key={i} className="hover:bg-slate-800/50 transition">
                    <td className="py-3.5 px-4 font-mono font-bold text-emerald-400">
                      {r.handoverRefNo}
                    </td>
                    <td className="py-3.5 px-4 font-mono">
                      <div className="text-white font-bold">{r.lotId}</div>
                      <div className="text-[11px] text-slate-400">{r.collectorRefId}</div>
                    </td>
                    <td className="py-3.5 px-4">
                      <span className="px-2 py-0.5 rounded bg-slate-800 text-slate-200 border border-slate-700 font-semibold">
                        {formatEnumLabel(r.category, t as unknown as Record<string, string>)}
                      </span>
                    </td>
                    <td className="py-3.5 px-4 font-bold text-white">
                      {r.measuredWeightKg.toFixed(1)} kg
                    </td>
                    <td className="py-3.5 px-4 font-bold text-emerald-400 text-sm">
                      ₹{r.finalPrice.toLocaleString()}
                    </td>
                    <td className="py-3.5 px-4">
                      {activeFilterTab === "double_confirmed" ? (
                        <span className="inline-flex items-center space-x-1 px-2 py-1 rounded-full text-[10px] font-bold bg-emerald-950 text-emerald-300 border border-emerald-700">
                          <CheckCircle2 className="w-3 h-3 text-emerald-400" />
                          <span>{t.doubleConfirmedBadge}</span>
                        </span>
                      ) : (
                        <span className="inline-flex items-center space-x-1 px-2 py-1 rounded-full text-[10px] font-bold bg-amber-950 text-amber-300 border border-amber-700">
                          <Clock className="w-3 h-3 text-amber-400" />
                          <span>{t.pendingCollectorBadge}</span>
                        </span>
                      )}
                    </td>
                    <td className="py-3.5 px-4 text-slate-400 text-[11px]">
                      {new Date(r.confirmedAt).toLocaleString("en-IN", {
                        dateStyle: "short",
                        timeStyle: "short",
                      })}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
}
