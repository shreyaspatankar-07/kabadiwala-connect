"use client";

import React, { useCallback, useEffect, useMemo, useState } from "react";
import { Download, FileSpreadsheet, FileText, Eye, Loader2, AlertTriangle } from "lucide-react";
import {
  CEPR_QUARTER_OPTIONS,
  buildCeprRows,
  downloadCeprCsv,
  getSampleComplianceManifest,
  selectVerifiedHandovers,
  type CeprQuarter,
} from "../../lib/ceprExport";
import { fetchSettledLotsApi } from "../../lib/api";
import type { HandoverRecord } from "../../lib/types";
import { CompliancePrintModal } from "./CompliancePrintModal";

export interface CeprComplianceExportBarProps {
  recyclerId: string;
  recyclerName: string;
}

export function CeprComplianceExportBar({
  recyclerId,
  recyclerName,
}: CeprComplianceExportBarProps) {
  const [quarter, setQuarter] = useState<CeprQuarter>("ALL");
  const [handovers, setHandovers] = useState<HandoverRecord[]>([]);
  const [loading, setLoading] = useState(true);
  const [notice, setNotice] = useState<string | null>(null);
  const [modal, setModal] = useState<{ records: HandoverRecord[]; isSample: boolean } | null>(
    null
  );

  useEffect(() => {
    let cancelled = false;
    (async () => {
      setLoading(true);
      const records = await fetchSettledLotsApi("all");
      if (!cancelled) {
        setHandovers(records);
        setLoading(false);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, []);

  const verified = useMemo(() => selectVerifiedHandovers(handovers), [handovers]);

  const liveRows = useMemo(
    () => buildCeprRows(verified, recyclerId, recyclerName, quarter),
    [verified, recyclerId, recyclerName, quarter]
  );

  const flash = useCallback((message: string) => {
    setNotice(message);
    window.setTimeout(() => setNotice(null), 6000);
  }, []);

  const handleExportCsv = () => {
    const count = downloadCeprCsv(verified, recyclerId, recyclerName, quarter);
    if (count === 0) {
      flash(
        `No verified handovers match ${quarter === "ALL" ? "any quarter" : quarter}. Reconcile pending handovers before exporting.`
      );
      return;
    }
    flash(
      `CEPR CSV exported — ${count} verified manifest${count === 1 ? "" : "s"} for ${quarter === "ALL" ? "all quarters" : quarter}.`
    );
  };

  const handleLivePdf = () => {
    if (liveRows.length === 0) {
      flash(
        `No verified handovers match ${quarter === "ALL" ? "any quarter" : quarter}. The Form-V / Form-10 preview would be empty.`
      );
      return;
    }
    setModal({ records: verified, isSample: false });
  };

  return (
    <>
      <div className="rounded-2xl border border-emerald-800/60 bg-gradient-to-r from-slate-900 via-slate-900 to-emerald-950 p-4 shadow-xl">
        <div className="flex flex-col gap-3 xl:flex-row xl:items-center xl:justify-between">
          <div className="flex items-center space-x-2">
            <FileSpreadsheet className="h-5 w-5 flex-shrink-0 text-emerald-400" />
            <div>
              <h2 className="text-sm font-black text-white">CPCB EPR Compliance Export</h2>
              <p className="text-[11px] text-slate-400">
                {recyclerId || "REC-A"} • {verified.length} verified handover
                {verified.length === 1 ? "" : "s"} •{" "}
                {loading ? "loading ledger…" : `${liveRows.length} in selected period`}
              </p>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <label className="flex items-center space-x-1.5">
              <span className="text-[10px] font-bold uppercase text-slate-400">Quarter</span>
              <select
                value={quarter}
                onChange={(event) => setQuarter(event.target.value as CeprQuarter)}
                aria-label="Reporting quarter"
                data-testid="cepr-quarter-select"
                className="rounded-lg border border-slate-700 bg-slate-800 px-2.5 py-2 text-xs font-bold text-white focus:border-emerald-500 focus:outline-none"
              >
                {CEPR_QUARTER_OPTIONS.map((option) => (
                  <option key={option.value} value={option.value}>
                    {option.label}
                  </option>
                ))}
              </select>
            </label>

            <button
              type="button"
              onClick={handleExportCsv}
              disabled={loading}
              data-testid="cepr-export-csv"
              className="flex items-center space-x-1.5 rounded-lg bg-emerald-600 px-3 py-2 text-xs font-bold text-white transition hover:bg-emerald-500 disabled:opacity-50"
            >
              {loading ? (
                <Loader2 className="h-3.5 w-3.5 animate-spin" />
              ) : (
                <Download className="h-3.5 w-3.5" />
              )}
              <span>Export CEPR CSV</span>
            </button>

            <button
              type="button"
              onClick={handleLivePdf}
              disabled={loading}
              data-testid="cepr-download-forms"
              className="flex items-center space-x-1.5 rounded-lg border border-slate-700 bg-slate-800 px-3 py-2 text-xs font-bold text-slate-100 transition hover:bg-slate-700 disabled:opacity-50"
            >
              <FileText className="h-3.5 w-3.5 text-emerald-400" />
              <span>Download Form-V &amp; Form-10 PDF</span>
            </button>

            <button
              type="button"
              onClick={() =>
                setModal({
                  records: getSampleComplianceManifest(recyclerId, recyclerName),
                  isSample: true,
                })
              }
              data-testid="cepr-preview-sample"
              className="flex items-center space-x-1.5 rounded-lg border border-amber-700/70 bg-amber-950/60 px-3 py-2 text-xs font-bold text-amber-200 transition hover:bg-amber-900/60"
            >
              <Eye className="h-3.5 w-3.5" />
              <span>Preview Sample Form-V / Form-10 PDF</span>
            </button>
          </div>
        </div>

        {notice && (
          <div
            role="status"
            className="mt-3 flex items-start space-x-2 rounded-lg border border-amber-700 bg-amber-950/70 px-3 py-2 text-[11px] font-semibold text-amber-200"
          >
            <AlertTriangle className="mt-0.5 h-3.5 w-3.5 flex-shrink-0 text-amber-400" />
            <span>{notice}</span>
          </div>
        )}
      </div>

      {modal && (
        <CompliancePrintModal
          records={modal.records}
          recyclerId={recyclerId}
          recyclerName={recyclerName}
          quarter={modal.isSample ? "ALL" : quarter}
          isSamplePreview={modal.isSample}
          onClose={() => setModal(null)}
        />
      )}
    </>
  );
}
