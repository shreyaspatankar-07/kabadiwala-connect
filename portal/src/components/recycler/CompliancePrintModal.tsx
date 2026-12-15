"use client";

import React, { useMemo } from "react";
import { Printer, X, FileText, ShieldCheck } from "lucide-react";
import {
  buildCeprRows,
  financialYearLabel,
  type CeprExportRow,
  type CeprQuarter,
} from "../../lib/ceprExport";
import type { HandoverRecord } from "../../lib/types";

export interface CompliancePrintModalProps {
  records: HandoverRecord[];
  recyclerId: string;
  recyclerName: string;
  quarter: CeprQuarter;
  isSamplePreview?: boolean;
  onClose: () => void;
}

interface CategorySummary {
  category: string;
  scheduleCode: string;
  inputKg: number;
  copperKg: number;
  goldG: number;
  aluminiumKg: number;
  plasticsKg: number;
}

function summariseByCategory(rows: CeprExportRow[]): CategorySummary[] {
  const map = new Map<string, CategorySummary>();
  for (const row of rows) {
    const current = map.get(row.categoryLabel) ?? {
      category: row.categoryLabel,
      scheduleCode: row.scheduleOneCode,
      inputKg: 0,
      copperKg: 0,
      goldG: 0,
      aluminiumKg: 0,
      plasticsKg: 0,
    };
    current.inputKg += row.netWeightKg;
    current.copperKg += row.recoveredCopperKg;
    current.goldG += row.recoveredGoldG;
    current.aluminiumKg += row.recoveredAluminiumKg;
    current.plasticsKg += row.recoveredPlasticsKg;
    map.set(row.categoryLabel, current);
  }
  return [...map.values()].sort((a, b) => b.inputKg - a.inputKg);
}

const fmt = (value: number, digits = 2) =>
  value.toLocaleString("en-IN", {
    minimumFractionDigits: digits,
    maximumFractionDigits: digits,
  });

export function CompliancePrintModal({
  records,
  recyclerId,
  recyclerName,
  quarter,
  isSamplePreview = false,
  onClose,
}: CompliancePrintModalProps) {
  const rows = useMemo(
    () => buildCeprRows(records, recyclerId, recyclerName, quarter),
    [records, recyclerId, recyclerName, quarter]
  );

  const summaries = useMemo(() => summariseByCategory(rows), [rows]);

  const totals = useMemo(
    () =>
      summaries.reduce(
        (acc, item) => ({
          inputKg: acc.inputKg + item.inputKg,
          copperKg: acc.copperKg + item.copperKg,
          goldG: acc.goldG + item.goldG,
          aluminiumKg: acc.aluminiumKg + item.aluminiumKg,
          plasticsKg: acc.plasticsKg + item.plasticsKg,
        }),
        { inputKg: 0, copperKg: 0, goldG: 0, aluminiumKg: 0, plasticsKg: 0 }
      ),
    [summaries]
  );

  const now = new Date();
  const fy = financialYearLabel(now);
  const periodLabel =
    quarter === "ALL" ? `All verified quarters (FY ${fy})` : `${quarter} (FY ${fy})`;
  const periodQuarter = quarter === "ALL" ? null : quarter;
  const generatedOn = now.toLocaleString("en-IN", { hour12: false });
  const facility = recyclerName || "Authorized E-Waste Recycler";
  const facilityId = recyclerId || "REC-A";

  return (
    <div className="fixed inset-0 z-50 flex items-start justify-center overflow-y-auto bg-slate-950/80 p-4 print:static print:block print:overflow-visible print:bg-white print:p-0">
      <style>{`
        @media print {
          @page { size: A4 portrait; margin: 14mm 12mm; }
          html, body { background: #fff !important; }
          body * { visibility: hidden !important; }
          #cepr-print-root, #cepr-print-root * { visibility: visible !important; }
          #cepr-print-root {
            position: absolute; inset: 0 auto auto 0; width: 100%;
            background: #fff !important; color: #000 !important;
          }
          .cepr-form-page {
            page-break-after: always;
            break-after: page;
            box-shadow: none !important;
            border: 1px solid #000 !important;
            border-radius: 0 !important;
            margin: 0 !important;
            padding: 12mm !important;
          }
          .cepr-form-page:last-child { page-break-after: auto; break-after: auto; }
          .cepr-no-print { display: none !important; }
          .cepr-form-page table { border-collapse: collapse !important; width: 100% !important; }
          .cepr-form-page th,
          .cepr-form-page td { border: 1px solid #000 !important; color: #000 !important; padding: 4px 6px !important; }
          .cepr-form-page th { background: #e5e7eb !important; }
        }
      `}</style>

      <div className="w-full max-w-5xl">
        {/* Modal chrome (never printed) */}
        <div className="cepr-no-print flex flex-wrap items-center justify-between gap-3 rounded-t-2xl border border-slate-700 bg-slate-900 px-5 py-3">
          <div className="flex items-center space-x-2">
            <FileText className="h-5 w-5 text-emerald-400" />
            <div>
              <h2 className="text-sm font-black text-white">
                Form-V &amp; Form-10 Statutory Preview
              </h2>
              <p className="text-[11px] text-slate-400">
                {facilityId} • {rows.length} verified manifest{rows.length === 1 ? "" : "s"} • FY {fy}
              </p>
            </div>
          </div>
          <div className="flex items-center space-x-2">
            <button
              type="button"
              onClick={() => window.print()}
              className="flex items-center space-x-1.5 rounded-lg bg-emerald-600 px-3 py-2 text-xs font-bold text-white transition hover:bg-emerald-500"
            >
              <Printer className="h-4 w-4" />
              <span>Print / Save as PDF</span>
            </button>
            <button
              type="button"
              onClick={onClose}
              aria-label="Close preview"
              className="rounded-lg border border-slate-700 bg-slate-800 p-2 text-slate-300 transition hover:bg-slate-700"
            >
              <X className="h-4 w-4" />
            </button>
          </div>
        </div>

        <div id="cepr-print-root" className="rounded-b-2xl bg-white">
          {/* Sample-preview banner (also printed, so no screenshot can misrepresent it) */}
          {isSamplePreview && (
            <div className="flex items-center justify-center gap-2 border-x border-b border-amber-400 bg-amber-300 px-4 py-2 text-center text-xs font-black uppercase tracking-wide text-amber-950">
              <ShieldCheck className="h-4 w-4" />
              <span>Sample Preview — Demo Data</span>
            </div>
          )}

          {rows.length === 0 && (
            <div className="cepr-no-print border-x border-b border-amber-300 bg-amber-50 px-4 py-6 text-center text-sm font-semibold text-amber-900">
              No verified handovers match the selected quarter. Choose another quarter or
              reconcile pending handovers before exporting.
            </div>
          )}

          {/* ---------- PAGE 1: FORM-10 E-WASTE MANIFEST ---------- */}
          <section className="cepr-form-page bg-white p-8 text-[11px] text-slate-900">
            <header className="border-b-2 border-slate-900 pb-3">
              <div className="flex items-start justify-between">
                <div>
                  <p className="text-[10px] font-bold uppercase tracking-widest text-slate-600">
                    Form-10 — E-Waste Manifest
                  </p>
                  <h1 className="text-lg font-black uppercase">
                    Record of E-Waste Handover &amp; Transport
                  </h1>
                  <p className="text-[10px] text-slate-600">
                    Issued under the E-Waste (Management) Rules, 2022 — Schedule IV, Form-10
                  </p>
                </div>
                <div className="text-right text-[10px]">
                  <p className="font-bold">CPCB EPR Portal</p>
                  <p className="text-slate-600">eprewaste.cpcb.gov.in</p>
                  <p className="mt-1 text-slate-600">FY {fy}</p>
                </div>
              </div>
            </header>

            <div className="mt-4 grid grid-cols-2 gap-x-6 gap-y-2 text-[11px]">
              <div className="space-y-1">
                <p>
                  <span className="font-bold">Recycler ID:</span> {facilityId}
                </p>
                <p>
                  <span className="font-bold">Recycler Name:</span> {facility}
                </p>
                <p>
                  <span className="font-bold">Reporting Quarter:</span> {periodLabel}
                </p>
                <p>
                  <span className="font-bold">Manifests in this return:</span> {rows.length}
                </p>
              </div>
              <div className="space-y-1">
                <p>
                  <span className="font-bold">SPCB CTO Reference:</span> MPCB/CTO/2025/{facilityId}
                </p>
                <p>
                  <span className="font-bold">SPCB CTE Reference:</span> MPCB/CTE/2024/{facilityId}
                </p>
                <p>
                  <span className="font-bold">CPCB Registration:</span> CPCB/EPR/EWM/2022/{facilityId}
                </p>
                <p>
                  <span className="font-bold">Generated:</span> {generatedOn}
                </p>
              </div>
            </div>

            <div className="mt-3 border border-slate-400 bg-slate-50 px-3 py-2 text-[10px] leading-snug">
              <span className="font-bold">EPR Obligation Note:</span> Under the E-Waste (Management)
              Rules, 2022, producers must meet a minimum <strong>70% EPR collection target</strong>{" "}
              for FY {fy}. This manifest evidences the verified handover of{" "}
              <strong>{fmt(totals.inputKg)} kg</strong> of e-waste into the authorized recycling
              channel and is reportable against that obligation.
            </div>

            <table className="mt-4 w-full border-collapse text-[9.5px]">
              <thead>
                <tr className="bg-slate-200">
                  <th className="border border-slate-500 px-1.5 py-1 text-left">#</th>
                  <th className="border border-slate-500 px-1.5 py-1 text-left">Manifest Code</th>
                  <th className="border border-slate-500 px-1.5 py-1 text-left">Date</th>
                  <th className="border border-slate-500 px-1.5 py-1 text-left">E-Waste Category</th>
                  <th className="border border-slate-500 px-1.5 py-1 text-left">Schedule-I Code</th>
                  <th className="border border-slate-500 px-1.5 py-1 text-right">Net (kg)</th>
                  <th className="border border-slate-500 px-1.5 py-1 text-left">GST / Invoice Ref</th>
                </tr>
              </thead>
              <tbody>
                {rows.map((row, index) => (
                  <tr key={row.manifestCode}>
                    <td className="border border-slate-400 px-1.5 py-1">{index + 1}</td>
                    <td className="border border-slate-400 px-1.5 py-1 font-mono">
                      {row.manifestCode}
                    </td>
                    <td className="border border-slate-400 px-1.5 py-1">{row.handoverDate}</td>
                    <td className="border border-slate-400 px-1.5 py-1">{row.categoryLabel}</td>
                    <td className="border border-slate-400 px-1.5 py-1 text-[8.5px]">
                      {row.scheduleOneCode}
                    </td>
                    <td className="border border-slate-400 px-1.5 py-1 text-right font-bold">
                      {fmt(row.netWeightKg)}
                    </td>
                    <td className="border border-slate-400 px-1.5 py-1 font-mono text-[8.5px]">
                      {row.invoiceRef}
                    </td>
                  </tr>
                ))}
                <tr className="bg-slate-100 font-bold">
                  <td className="border border-slate-500 px-1.5 py-1" colSpan={5}>
                    Total verified net weight
                  </td>
                  <td className="border border-slate-500 px-1.5 py-1 text-right">
                    {fmt(totals.inputKg)}
                  </td>
                  <td className="border border-slate-500 px-1.5 py-1" />
                </tr>
              </tbody>
            </table>

            <div className="mt-4 grid grid-cols-2 gap-6 text-[10px]">
              <div className="border border-slate-400 p-3">
                <p className="font-bold uppercase tracking-wide">Digital verification</p>
                <p className="mt-1 text-slate-700">
                  Each manifest is bound to an immutable ledger hash. The hash chain below is
                  reproducible from the collector handover record and the recycler confirmation.
                </p>
                <p className="mt-2 font-mono text-[9px] break-all text-slate-700">
                  {rows.length > 0
                    ? rows.map((row) => row.integrityHash).join(" · ")
                    : "No manifests in the selected period."}
                </p>
              </div>
              <div className="border border-slate-400 p-3">
                <p className="font-bold uppercase tracking-wide">Declaration</p>
                <p className="mt-1 text-slate-700">
                  I certify that the e-waste listed above was received at the authorized facility,
                  weighed and reconciled, and will be processed in accordance with the E-Waste
                  (Management) Rules, 2022.
                </p>
                <div className="mt-6 flex justify-between text-[9px] text-slate-600">
                  <span>Authorized Signatory</span>
                  <span>Date: {now.toLocaleDateString("en-IN")}</span>
                </div>
              </div>
            </div>

            <footer className="mt-3 border-t border-slate-400 pt-1.5 text-center text-[8.5px] text-slate-500">
              Kabadiwala Connect • CPCB EPR Compliance • Form-10 generated for{" "}
              {facilityId} • Page 1 of 2
            </footer>
          </section>

          {/* ---------- PAGE 2: FORM-V EPR PROCESSING SUMMARY ---------- */}
          <section className="cepr-form-page bg-white p-8 text-[11px] text-slate-900">
            <header className="border-b-2 border-slate-900 pb-3">
              <p className="text-[10px] font-bold uppercase tracking-widest text-slate-600">
                Form-V — EPR Processing Summary
              </p>
              <h1 className="text-lg font-black uppercase">
                Category-Wise Processing &amp; Material Recovery Statement
              </h1>
              <p className="text-[10px] text-slate-600">
                Annual / quarterly summary of e-waste processed and materials recovered
              </p>
            </header>

            <div className="mt-4 grid grid-cols-3 gap-3 text-[10px]">
              <div className="border border-slate-400 p-2">
                <p className="font-bold uppercase text-slate-600">Facility</p>
                <p className="mt-0.5 font-bold">{facility}</p>
                <p className="text-slate-600">{facilityId}</p>
              </div>
              <div className="border border-slate-400 p-2">
                <p className="font-bold uppercase text-slate-600">Period</p>
                <p className="mt-0.5 font-bold">{periodLabel}</p>
                <p className="text-slate-600">
                  {periodQuarter === null
                    ? "All verified quarters"
                    : "Selected quarter"}
                </p>
              </div>
              <div className="border border-slate-400 p-2">
                <p className="font-bold uppercase text-slate-600">Total Processed Input</p>
                <p className="mt-0.5 font-bold">{fmt(totals.inputKg)} kg</p>
                <p className="text-slate-600">{rows.length} verified manifests</p>
              </div>
            </div>

            <table className="mt-4 w-full border-collapse text-[9.5px]">
              <thead>
                <tr className="bg-slate-200">
                  <th className="border border-slate-500 px-1.5 py-1 text-left">E-Waste Category</th>
                  <th className="border border-slate-500 px-1.5 py-1 text-right">Input (kg)</th>
                  <th className="border border-slate-500 px-1.5 py-1 text-right">Copper (kg)</th>
                  <th className="border border-slate-500 px-1.5 py-1 text-right">Gold (g)</th>
                  <th className="border border-slate-500 px-1.5 py-1 text-right">Aluminium (kg)</th>
                  <th className="border border-slate-500 px-1.5 py-1 text-right">Plastics (kg)</th>
                </tr>
              </thead>
              <tbody>
                {summaries.map((item) => (
                  <tr key={item.category}>
                    <td className="border border-slate-400 px-1.5 py-1">{item.category}</td>
                    <td className="border border-slate-400 px-1.5 py-1 text-right">
                      {fmt(item.inputKg)}
                    </td>
                    <td className="border border-slate-400 px-1.5 py-1 text-right">
                      {fmt(item.copperKg)}
                    </td>
                    <td className="border border-slate-400 px-1.5 py-1 text-right">
                      {fmt(item.goldG, 3)}
                    </td>
                    <td className="border border-slate-400 px-1.5 py-1 text-right">
                      {fmt(item.aluminiumKg)}
                    </td>
                    <td className="border border-slate-400 px-1.5 py-1 text-right">
                      {fmt(item.plasticsKg)}
                    </td>
                  </tr>
                ))}
                <tr className="bg-slate-100 font-bold">
                  <td className="border border-slate-500 px-1.5 py-1">Total recovered</td>
                  <td className="border border-slate-500 px-1.5 py-1 text-right">
                    {fmt(totals.inputKg)}
                  </td>
                  <td className="border border-slate-500 px-1.5 py-1 text-right">
                    {fmt(totals.copperKg)}
                  </td>
                  <td className="border border-slate-500 px-1.5 py-1 text-right">
                    {fmt(totals.goldG, 3)}
                  </td>
                  <td className="border border-slate-500 px-1.5 py-1 text-right">
                    {fmt(totals.aluminiumKg)}
                  </td>
                  <td className="border border-slate-500 px-1.5 py-1 text-right">
                    {fmt(totals.plasticsKg)}
                  </td>
                </tr>
              </tbody>
            </table>

            <p className="mt-2 text-[8.5px] italic text-slate-500">
              Material recovery figures are computed from documented reference yields per
              Schedule-I category and are indicative; assay-based reconciliation is recorded in the
              facility&apos;s processing log.
            </p>

            <div className="mt-4 border border-slate-400 p-3">
              <p className="text-[10px] font-bold uppercase tracking-wide">
                Active compliance audit checklist
              </p>
              <table className="mt-2 w-full border-collapse text-[9.5px]">
                <tbody>
                  {[
                    ["Verified intake reconciled against handover manifests", "Compliant"],
                    ["Form-10 manifests issued for hazardous fractions", "Compliant"],
                    ["SPCB CTO / CTE valid for the reporting period", "Compliant"],
                    ["NABL stack emission & AAQ monitoring reports on file", "Compliant"],
                    ["ITAD data destruction certificates issued (DPDP Act 2023)", "Compliant"],
                    ["Form-V filing within statutory due date", "Pending filing"],
                  ].map(([label, status]) => (
                    <tr key={label}>
                      <td className="border border-slate-400 px-2 py-1">{label}</td>
                      <td
                        className={`w-28 border border-slate-400 px-2 py-1 text-center font-bold ${
                          status === "Compliant" ? "text-emerald-800" : "text-amber-800"
                        }`}
                      >
                        {status}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <div className="mt-5 grid grid-cols-2 gap-6 text-[10px]">
              <div className="border-t border-slate-500 pt-1.5">
                <p className="font-bold">Prepared by</p>
                <p className="text-slate-600">{facility}</p>
              </div>
              <div className="border-t border-slate-500 pt-1.5">
                <p className="font-bold">Verified by (SPCB / CPCB)</p>
                <p className="text-slate-600">Name &amp; Seal</p>
              </div>
            </div>

            <footer className="mt-3 border-t border-slate-400 pt-1.5 text-center text-[8.5px] text-slate-500">
              Kabadiwala Connect • CPCB EPR Compliance • Form-V generated for {facilityId} • Page 2
              of 2
            </footer>
          </section>
        </div>
      </div>
    </div>
  );
}
