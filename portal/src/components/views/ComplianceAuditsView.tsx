"use client";

import React, { useState, useEffect, useCallback } from "react";
import { useAuth } from "../../context/AuthContext";
import { useLanguage } from "../../context/LanguageContext";
import {
  fetchComplianceAuditApi,
  updateComplianceAuditApi,
} from "../../lib/api";
import { CeprComplianceExportBar } from "../recycler/CeprComplianceExportBar";
import {
  ShieldCheck,
  Calendar,
  FileText,
  Download,
  Zap,
  AlertTriangle,
  Wind,
  HardHat,
  HardDrive,
  CheckCircle2,
  Plus,
  Upload,
  Printer,
  Save,
} from "lucide-react";

interface ComplianceState {
  recycler_id: string;
  readiness_percent: number;
  consented_capacity_mt: number;
  utilized_capacity_mt: number;
  next_deadline: string;
  verified_intake_kg: number;
  recovered_totals: {
    copper_kg: number;
    iron_kg: number;
    aluminium_kg: number;
    precious_metals_g: number;
    hazardous_residue_kg: number;
  };
  form_v: {
    financial_year: string;
    due_date: string;
    submitted: boolean;
    water_consumption_kl_day: number;
    power_consumption_kwh: number;
    notes: string;
  };
  epr_recovery: {
    monthly_electricity_kwh: number;
    target_recovery_pct: number;
    battery_rules_compliant: boolean;
  };
  hazardous_manifests: Array<{
    manifest_id: string;
    lot_id: string;
    waste_type: string;
    quantity_kg: number;
    tsdf_facility: string;
    disposal_status: string;
    date: string;
  }>;
  pollution_monitoring: {
    cto_number: string;
    cto_valid_till: string;
    stack_emission_report: string;
    aaq_report: string;
    etp_report: string;
  };
  safety_fire: {
    fire_noc_number: string;
    fire_noc_valid_till: string;
    checklist: Record<string, boolean>;
  };
  itad_destruction: Array<{
    certificate_id: string;
    lot_id: string;
    drive_serial: string;
    media_type: string;
    sanitization_method: string;
    destroyed_at: string;
    verified_by: string;
  }>;
}

const DEFAULT_LOCAL_STATE = (recyclerId: string): ComplianceState => ({
  recycler_id: recyclerId,
  readiness_percent: 73,
  consented_capacity_mt: 250,
  utilized_capacity_mt: 14.8,
  next_deadline: "2026-09-30",
  verified_intake_kg: 14800,
  recovered_totals: {
    copper_kg: 2140,
    iron_kg: 4650,
    aluminium_kg: 1890,
    precious_metals_g: 42.5,
    hazardous_residue_kg: 610,
  },
  form_v: {
    financial_year: "2025-26",
    due_date: "2026-09-30",
    submitted: false,
    water_consumption_kl_day: 1.8,
    power_consumption_kwh: 4200,
    notes: "",
  },
  epr_recovery: {
    monthly_electricity_kwh: 4200,
    target_recovery_pct: 85,
    battery_rules_compliant: true,
  },
  hazardous_manifests: [
    {
      manifest_id: `F10-${recyclerId}-001`,
      lot_id: "KC-MH-2609-C71E",
      waste_type: "Lead-Acid SLA / Electrolyte Residue",
      quantity_kg: 24,
      tsdf_facility: "Mumbai Waste Management Ltd (Taloja TSDF)",
      disposal_status: "manifest_issued",
      date: "2026-09-25",
    },
  ],
  pollution_monitoring: {
    cto_number: `MPCB/CTO/2025/${recyclerId}`,
    cto_valid_till: "2027-08-31",
    stack_emission_report: "NABL_Stack_Q3_2026.pdf",
    aaq_report: "NABL_AAQ_Q3_2026.pdf",
    etp_report: "",
  },
  safety_fire: {
    fire_noc_number: `MIDC/FIRE/NOC/${recyclerId}-2026`,
    fire_noc_valid_till: "2027-03-31",
    checklist: {
      ppe_gloves_masks: true,
      machine_guarding: true,
      fume_extraction: true,
      eyewash_station: false,
      fire_extinguishers: true,
    },
  },
  itad_destruction: [
    {
      certificate_id: `ITAD-${recyclerId}-001`,
      lot_id: "KC-MH-2609-A48F",
      drive_serial: "WD-WCAV5D981234",
      media_type: "Enterprise SATA HDD / SSD",
      sanitization_method: "NIST SP 800-88 Purge + Physical Shred",
      destroyed_at: "2026-09-25T15:30:00Z",
      verified_by: recyclerId,
    },
  ],
});

export function ComplianceAuditsView() {
  const { user } = useAuth();
  const { t } = useLanguage();
  const recyclerId = user?.recyclerId || "";
  const [data, setData] = useState<ComplianceState>(() =>
    DEFAULT_LOCAL_STATE(recyclerId || "REC-FACILITY")
  );
  const [saving, setSaving] = useState(false);
  const [bannerMsg, setBannerMsg] = useState<string | null>(null);

  // New Form 10 Manifest inputs
  const [newManifestLot, setNewManifestLot] = useState("");
  const [newManifestWaste, setNewManifestWaste] = useState("Lead-Acid SLA / Electrolyte Residue");
  const [newManifestQty, setNewManifestQty] = useState("15");

  // New ITAD drive serial inputs
  const [newDriveSerial, setNewDriveSerial] = useState("");
  const [newDriveLot, setNewDriveLot] = useState("");
  const [newDriveMethod, setNewDriveMethod] = useState("NIST SP 800-88 Purge + Physical Shred");

  const loadCompliance = useCallback(async () => {
    if (!recyclerId) return;
    const remote = await fetchComplianceAuditApi(recyclerId);
    if (remote) {
      setData(remote);
    }
  }, [recyclerId]);

  useEffect(() => {
    loadCompliance();
  }, [loadCompliance]);

  const persistUpdate = async (patch: Record<string, unknown>, message: string) => {
    setSaving(true);
    if (recyclerId) {
      const updated = await updateComplianceAuditApi(recyclerId, patch);
      if (updated) {
        setData(updated);
      }
    }
    setSaving(false);
    setBannerMsg(message);
    setTimeout(() => setBannerMsg(null), 4000);
  };

  const handleExportFormV = () => {
    const summaryText = [
      "ENVIRONMENTAL STATEMENT (FORM V - RULE 14, EP RULES 1986)",
      `Recycler ID: ${data.recycler_id}`,
      `Financial Year: ${data.form_v.financial_year}`,
      `Due Date: ${data.form_v.due_date}`,
      `Verified E-Waste Intake (kg): ${data.verified_intake_kg}`,
      `Consented Capacity Utilization: ${data.utilized_capacity_mt} / ${data.consented_capacity_mt} MT`,
      `Recovered Copper (kg): ${data.recovered_totals.copper_kg}`,
      `Recovered Iron (kg): ${data.recovered_totals.iron_kg}`,
      `Recovered Aluminium (kg): ${data.recovered_totals.aluminium_kg}`,
      `Recovered Precious Metals (g): ${data.recovered_totals.precious_metals_g}`,
      `Hazardous Residue Sent to TSDF (kg): ${data.recovered_totals.hazardous_residue_kg}`,
      `Water Consumption (KL/day): ${data.form_v.water_consumption_kl_day}`,
      `Power Consumption (kWh): ${data.form_v.power_consumption_kwh}`,
      `Status: ${data.form_v.submitted ? "SUBMITTED" : "DRAFT"}`,
    ].join("\n");

    const blob = new Blob([summaryText], { type: "text/plain;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `Form_V_Summary_${data.recycler_id}_${data.form_v.financial_year}.txt`;
    a.click();
    URL.revokeObjectURL(url);
  };

  const handleDownloadItadCertificate = (item: ComplianceState["itad_destruction"][number]) => {
    const win = window.open("", "_blank", "width=800,height=650");
    if (!win) return;
    win.document.write(`
      <html>
        <head>
          <title>Certificate of Data Destruction - ${item.certificate_id}</title>
          <style>
            body { font-family: Arial, sans-serif; padding: 36px; color: #0f172a; }
            .box { border: 2px solid #059669; padding: 28px; border-radius: 12px; }
            h1 { color: #065f46; margin-bottom: 4px; }
            .meta { color: #475569; font-size: 13px; margin-bottom: 20px; }
            table { width: 100%; border-collapse: collapse; margin-top: 16px; }
            td { border: 1px solid #cbd5e1; padding: 10px; font-size: 14px; }
            td:first-child { font-weight: bold; width: 38%; background: #f8fafc; }
            .footer { margin-top: 28px; font-size: 12px; color: #475569; }
          </style>
        </head>
        <body>
          <div class="box">
            <h1>Certificate of Data Destruction (ITAD)</h1>
            <div class="meta">Issued under Digital Personal Data Protection (DPDP) Act 2023 & CPCB E-Waste Rules 2022</div>
            <table>
              <tr><td>Certificate ID</td><td>${item.certificate_id}</td></tr>
              <tr><td>Authorized Recycler</td><td>${user?.name || data.recycler_id} (${data.recycler_id})</td></tr>
              <tr><td>Lot Reference</td><td>${item.lot_id}</td></tr>
              <tr><td>Drive / Media Serial</td><td>${item.drive_serial}</td></tr>
              <tr><td>Media Type</td><td>${item.media_type}</td></tr>
              <tr><td>Sanitization Method</td><td>${item.sanitization_method}</td></tr>
              <tr><td>Destroyed Timestamp</td><td>${item.destroyed_at}</td></tr>
            </table>
            <div class="footer">
              Verified digitally by ${item.verified_by}. Print or save as PDF for statutory audit records.
            </div>
          </div>
          <script>window.print();</script>
        </body>
      </html>
    `);
    win.document.close();
  };

  const totalRecoveredKg =
    data.recovered_totals.copper_kg +
    data.recovered_totals.iron_kg +
    data.recovered_totals.aluminium_kg +
    data.recovered_totals.precious_metals_g / 1000;
  const intakeBase = data.verified_intake_kg > 0 ? data.verified_intake_kg : 14800;
  const recoveryYieldPct = Math.min(100, Math.round((totalRecoveredKg / intakeBase) * 100));
  const kwhPerMt =
    data.utilized_capacity_mt > 0
      ? Math.round(data.epr_recovery.monthly_electricity_kwh / data.utilized_capacity_mt)
      : 0;
  const capacityPct = Math.min(
    100,
    Math.round((data.utilized_capacity_mt / data.consented_capacity_mt) * 100)
  );

  return (
    <div className="space-y-6">
      {/* CPCB CEPR statutory export (CSV + Form-V / Form-10 print) */}
      <CeprComplianceExportBar
        recyclerId={recyclerId}
        recyclerName={user?.name || "Authorized Recycler"}
      />

      {/* Audit Readiness Header */}
      <div className="bg-gradient-to-r from-emerald-950 via-slate-900 to-slate-900 border border-emerald-800/50 rounded-2xl p-6 shadow-xl">
        <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-4">
          <div className="space-y-1">
            <div className="flex items-center space-x-2">
              <ShieldCheck className="w-6 h-6 text-emerald-400" />
              <h1 className="text-2xl font-black text-white">{t.auditReadinessHeading}</h1>
            </div>
            <p className="text-xs text-slate-400">
              {data.recycler_id} • CPCB / SPCB / DPDP Act 2023 Statutory Compliance Console
            </p>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
            <div className="bg-slate-900/90 border border-emerald-700/50 rounded-xl px-4 py-3">
              <p className="text-[10px] uppercase font-bold text-slate-400">Overall Readiness</p>
              <p className="text-2xl font-black text-emerald-400">{data.readiness_percent}%</p>
            </div>
            <div className="bg-slate-900/90 border border-slate-700 rounded-xl px-4 py-3">
              <p className="text-[10px] uppercase font-bold text-slate-400">
                {t.consentedCapacityLabel}
              </p>
              <p className="text-lg font-black text-white">
                {data.utilized_capacity_mt} / {data.consented_capacity_mt} MT ({capacityPct}%)
              </p>
            </div>
            <div className="bg-slate-900/90 border border-amber-700/50 rounded-xl px-4 py-3">
              <p className="text-[10px] uppercase font-bold text-slate-400 flex items-center space-x-1">
                <Calendar className="w-3 h-3 text-amber-400" />
                <span>{t.nextDeadlineLabel}</span>
              </p>
              <p className="text-lg font-black text-amber-300">{data.next_deadline}</p>
            </div>
          </div>
        </div>
      </div>

      {bannerMsg && (
        <div className="bg-emerald-950/90 border border-emerald-600 text-emerald-200 px-4 py-3 rounded-xl flex items-center space-x-2 text-sm font-semibold">
          <CheckCircle2 className="w-5 h-5 text-emerald-400" />
          <span>{bannerMsg}</span>
        </div>
      )}

      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        {/* 1. Environmental Statement (Form V) */}
        <div className="bg-slate-900 border border-slate-800 rounded-2xl p-6 shadow-xl space-y-4">
          <div className="flex items-start justify-between gap-2">
            <h2 className="text-sm font-extrabold text-white flex items-center space-x-2">
              <FileText className="w-4 h-4 text-emerald-400 flex-shrink-0" />
              <span>{t.formVTitle}</span>
            </h2>
            <button
              type="button"
              onClick={handleExportFormV}
              className="bg-emerald-600 hover:bg-emerald-500 text-white text-xs font-bold px-3 py-1.5 rounded-lg flex items-center space-x-1.5 flex-shrink-0 transition"
            >
              <Download className="w-3.5 h-3.5" />
              <span>{t.exportFormVBtn}</span>
            </button>
          </div>
          <div className="grid grid-cols-2 gap-3 text-xs">
            <div className="bg-slate-950 border border-slate-800 rounded-xl p-3">
              <span className="text-slate-400 block text-[10px]">Verified Intake</span>
              <span className="text-white font-black text-base">
                {data.verified_intake_kg.toLocaleString()} kg
              </span>
            </div>
            <div className="bg-slate-950 border border-slate-800 rounded-xl p-3">
              <span className="text-slate-400 block text-[10px]">Recovered Output</span>
              <span className="text-emerald-400 font-black text-base">
                {totalRecoveredKg.toFixed(1)} kg
              </span>
            </div>
            <div>
              <label className="text-[10px] font-bold text-slate-400 block mb-1">
                Water (KL / day)
              </label>
              <input
                type="number"
                step="0.1"
                value={data.form_v.water_consumption_kl_day}
                onChange={(e) =>
                  setData((prev) => ({
                    ...prev,
                    form_v: {
                      ...prev.form_v,
                      water_consumption_kl_day: parseFloat(e.target.value) || 0,
                    },
                  }))
                }
                className="w-full bg-slate-800 border border-slate-700 rounded-lg px-3 py-1.5 text-xs text-white font-bold"
              />
            </div>
            <div className="flex items-end">
              <button
                type="button"
                disabled={saving}
                onClick={() =>
                  persistUpdate(
                    { form_v: { ...data.form_v, submitted: !data.form_v.submitted } },
                    "Form V status updated."
                  )
                }
                className={`w-full py-2 rounded-lg text-xs font-bold border transition ${
                  data.form_v.submitted
                    ? "bg-emerald-950 border-emerald-600 text-emerald-300"
                    : "bg-slate-800 border-slate-700 text-slate-200 hover:bg-slate-700"
                }`}
              >
                {data.form_v.submitted ? "Form V Marked Submitted ✓" : "Mark Form V Ready / Filed"}
              </button>
            </div>
          </div>
        </div>

        {/* 2. EPR & Material Recovery Audit */}
        <div className="bg-slate-900 border border-slate-800 rounded-2xl p-6 shadow-xl space-y-4">
          <h2 className="text-sm font-extrabold text-white flex items-center space-x-2">
            <Zap className="w-4 h-4 text-emerald-400 flex-shrink-0" />
            <span>{t.eprRecoveryTitle}</span>
          </h2>
          <div className="grid grid-cols-2 sm:grid-cols-4 gap-2 text-xs">
            <div className="bg-slate-950 border border-slate-800 rounded-xl p-2.5">
              <span className="text-[10px] text-slate-400 block">Copper</span>
              <span className="font-black text-white">{data.recovered_totals.copper_kg} kg</span>
            </div>
            <div className="bg-slate-950 border border-slate-800 rounded-xl p-2.5">
              <span className="text-[10px] text-slate-400 block">Iron</span>
              <span className="font-black text-white">{data.recovered_totals.iron_kg} kg</span>
            </div>
            <div className="bg-slate-950 border border-slate-800 rounded-xl p-2.5">
              <span className="text-[10px] text-slate-400 block">Aluminium</span>
              <span className="font-black text-white">{data.recovered_totals.aluminium_kg} kg</span>
            </div>
            <div className="bg-slate-950 border border-slate-800 rounded-xl p-2.5">
              <span className="text-[10px] text-slate-400 block">Gold / PM</span>
              <span className="font-black text-amber-400">
                {data.recovered_totals.precious_metals_g} g
              </span>
            </div>
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3 items-end text-xs">
            <div>
              <label className="text-[10px] font-bold text-slate-400 block mb-1">
                Monthly Electricity (kWh)
              </label>
              <input
                type="number"
                value={data.epr_recovery.monthly_electricity_kwh}
                onChange={(e) =>
                  setData((prev) => ({
                    ...prev,
                    epr_recovery: {
                      ...prev.epr_recovery,
                      monthly_electricity_kwh: parseFloat(e.target.value) || 0,
                    },
                  }))
                }
                className="w-full bg-slate-800 border border-slate-700 rounded-lg px-3 py-1.5 text-white font-bold"
              />
            </div>
            <div className="bg-slate-950 border border-slate-800 rounded-lg px-3 py-2">
              <span className="text-[10px] text-slate-400 block">Energy / Yield Ratio</span>
              <span className="font-black text-emerald-400">
                {kwhPerMt} kWh/MT • {recoveryYieldPct}% yield
              </span>
            </div>
            <button
              type="button"
              disabled={saving}
              onClick={() =>
                persistUpdate({ epr_recovery: data.epr_recovery }, "EPR recovery audit saved.")
              }
              className="bg-emerald-700 hover:bg-emerald-600 text-white font-bold py-2 px-3 rounded-lg flex items-center justify-center space-x-1 transition"
            >
              <Save className="w-3.5 h-3.5" />
              <span>Save EPR Check</span>
            </button>
          </div>
        </div>

        {/* 3. Hazardous Waste & Form 10 Manifest Audit */}
        <div className="bg-slate-900 border border-slate-800 rounded-2xl p-6 shadow-xl space-y-4">
          <h2 className="text-sm font-extrabold text-white flex items-center space-x-2">
            <AlertTriangle className="w-4 h-4 text-amber-400 flex-shrink-0" />
            <span>{t.hazardousTitle}</span>
          </h2>
          <div className="space-y-2 max-h-40 overflow-y-auto">
            {data.hazardous_manifests.map((m) => (
              <div
                key={m.manifest_id}
                className="bg-slate-950 border border-slate-800 rounded-xl p-3 flex items-center justify-between text-xs"
              >
                <div>
                  <span className="font-mono font-bold text-amber-400">{m.manifest_id}</span>
                  <span className="text-slate-400 ml-2">({m.lot_id})</span>
                  <p className="text-slate-300 text-[11px] mt-0.5">
                    {m.waste_type} • {m.quantity_kg} kg • {m.tsdf_facility}
                  </p>
                </div>
                <span className="px-2 py-0.5 rounded-full bg-emerald-950 text-emerald-300 border border-emerald-700 text-[10px] font-bold">
                  {m.disposal_status}
                </span>
              </div>
            ))}
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-4 gap-2 text-xs">
            <input
              type="text"
              placeholder="Lot ID"
              value={newManifestLot}
              onChange={(e) => setNewManifestLot(e.target.value)}
              className="bg-slate-800 border border-slate-700 rounded-lg px-2.5 py-1.5 text-white"
            />
            <input
              type="text"
              placeholder="Waste Type"
              value={newManifestWaste}
              onChange={(e) => setNewManifestWaste(e.target.value)}
              className="bg-slate-800 border border-slate-700 rounded-lg px-2.5 py-1.5 text-white"
            />
            <input
              type="number"
              placeholder="Qty (kg)"
              value={newManifestQty}
              onChange={(e) => setNewManifestQty(e.target.value)}
              className="bg-slate-800 border border-slate-700 rounded-lg px-2.5 py-1.5 text-white"
            />
            <button
              type="button"
              onClick={() => {
                if (!newManifestLot.trim()) return;
                const next = [
                  ...data.hazardous_manifests,
                  {
                    manifest_id: `F10-${data.recycler_id}-${data.hazardous_manifests.length + 1}`,
                    lot_id: newManifestLot.trim(),
                    waste_type: newManifestWaste,
                    quantity_kg: parseFloat(newManifestQty) || 0,
                    tsdf_facility: "Mumbai Waste Management Ltd (Taloja TSDF)",
                    disposal_status: "manifest_issued",
                    date: new Date().toISOString().slice(0, 10),
                  },
                ];
                setNewManifestLot("");
                persistUpdate({ hazardous_manifests: next }, "Form 10 manifest logged.");
              }}
              className="bg-amber-600 hover:bg-amber-500 text-white font-bold px-3 py-1.5 rounded-lg flex items-center justify-center space-x-1"
            >
              <Plus className="w-3.5 h-3.5" />
              <span>Add Form 10</span>
            </button>
          </div>
        </div>

        {/* 4. Air, Water & CTO Pollution Monitoring */}
        <div className="bg-slate-900 border border-slate-800 rounded-2xl p-6 shadow-xl space-y-4">
          <h2 className="text-sm font-extrabold text-white flex items-center space-x-2">
            <Wind className="w-4 h-4 text-blue-400 flex-shrink-0" />
            <span>{t.pollutionTitle}</span>
          </h2>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 text-xs">
            <div className="bg-slate-950 border border-slate-800 rounded-xl p-3">
              <span className="text-[10px] text-slate-400 block">CTO Number</span>
              <span className="font-mono font-bold text-white">
                {data.pollution_monitoring.cto_number}
              </span>
            </div>
            <div className="bg-slate-950 border border-slate-800 rounded-xl p-3">
              <span className="text-[10px] text-slate-400 block">CTO Valid Till</span>
              <span className="font-bold text-emerald-400">
                {data.pollution_monitoring.cto_valid_till}
              </span>
            </div>
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-3 gap-2 text-xs">
            {(
              [
                ["stack_emission_report", "Stack Report"],
                ["aaq_report", "AAQ Report"],
                ["etp_report", "ETP Report"],
              ] as const
            ).map(([field, label]) => (
              <label
                key={field}
                className="cursor-pointer bg-slate-800 hover:bg-slate-700 border border-slate-700 rounded-xl p-2.5 flex flex-col space-y-1 transition"
              >
                <span className="text-[10px] font-bold text-slate-400 flex items-center space-x-1">
                  <Upload className="w-3 h-3 text-blue-400" />
                  <span>{label}</span>
                </span>
                <span className="text-[11px] font-mono text-white truncate">
                  {data.pollution_monitoring[field] || "Upload NABL PDF"}
                </span>
                <input
                  type="file"
                  accept=".pdf,.png,.jpg"
                  className="hidden"
                  onChange={(e) => {
                    const file = e.target.files?.[0];
                    if (!file) return;
                    const updated = { ...data.pollution_monitoring, [field]: file.name };
                    persistUpdate(
                      { pollution_monitoring: updated },
                      `${label} (${file.name}) attached.`
                    );
                  }}
                />
              </label>
            ))}
          </div>
        </div>

        {/* 5. Safety, PPE & Fire Audit */}
        <div className="bg-slate-900 border border-slate-800 rounded-2xl p-6 shadow-xl space-y-4">
          <div className="flex items-center justify-between gap-2">
            <h2 className="text-sm font-extrabold text-white flex items-center space-x-2">
              <HardHat className="w-4 h-4 text-emerald-400 flex-shrink-0" />
              <span>{t.safetyFireTitle}</span>
            </h2>
            <span className="text-[11px] font-mono text-amber-300 bg-amber-950/70 border border-amber-800 px-2.5 py-1 rounded-lg">
              Fire NOC: {data.safety_fire.fire_noc_valid_till}
            </span>
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-2 text-xs">
            {Object.entries(data.safety_fire.checklist).map(([key, checked]) => (
              <button
                key={key}
                type="button"
                onClick={() => {
                  const updated = {
                    ...data.safety_fire,
                    checklist: { ...data.safety_fire.checklist, [key]: !checked },
                  };
                  persistUpdate({ safety_fire: updated }, "Safety checklist updated.");
                }}
                className={`p-2.5 rounded-xl border text-left font-bold flex items-center space-x-2 transition ${
                  checked
                    ? "bg-emerald-950/70 border-emerald-700 text-emerald-200"
                    : "bg-slate-950 border-slate-800 text-slate-400"
                }`}
              >
                <CheckCircle2
                  className={`w-4 h-4 ${checked ? "text-emerald-400" : "text-slate-600"}`}
                />
                <span>{key.replace(/_/g, " ").replace(/\b\w/g, (c) => c.toUpperCase())}</span>
              </button>
            ))}
          </div>
        </div>

        {/* 6. ITAD Data Destruction Audit */}
        <div className="bg-slate-900 border border-slate-800 rounded-2xl p-6 shadow-xl space-y-4">
          <h2 className="text-sm font-extrabold text-white flex items-center space-x-2">
            <HardDrive className="w-4 h-4 text-purple-400 flex-shrink-0" />
            <span>{t.itadTitle}</span>
          </h2>
          <div className="space-y-2 max-h-40 overflow-y-auto">
            {data.itad_destruction.map((item) => (
              <div
                key={item.certificate_id}
                className="bg-slate-950 border border-slate-800 rounded-xl p-3 flex items-center justify-between gap-2 text-xs"
              >
                <div className="min-w-0">
                  <span className="font-mono font-bold text-purple-300">
                    {item.drive_serial}
                  </span>
                  <span className="text-slate-400 ml-2">({item.lot_id})</span>
                  <p className="text-[11px] text-slate-400 truncate">{item.sanitization_method}</p>
                </div>
                <button
                  type="button"
                  onClick={() => handleDownloadItadCertificate(item)}
                  className="bg-purple-700 hover:bg-purple-600 text-white text-[11px] font-bold px-2.5 py-1.5 rounded-lg flex items-center space-x-1 flex-shrink-0"
                >
                  <Printer className="w-3.5 h-3.5" />
                  <span>PDF</span>
                </button>
              </div>
            ))}
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-3 gap-2 text-xs">
            <input
              type="text"
              placeholder="Drive Serial (e.g. WD-...)"
              value={newDriveSerial}
              onChange={(e) => setNewDriveSerial(e.target.value)}
              className="bg-slate-800 border border-slate-700 rounded-lg px-2.5 py-1.5 text-white"
            />
            <input
              type="text"
              placeholder="Lot ID"
              value={newDriveLot}
              onChange={(e) => setNewDriveLot(e.target.value)}
              className="bg-slate-800 border border-slate-700 rounded-lg px-2.5 py-1.5 text-white"
            />
            <button
              type="button"
              onClick={() => {
                if (!newDriveSerial.trim()) return;
                const next = [
                  ...data.itad_destruction,
                  {
                    certificate_id: `ITAD-${data.recycler_id}-${data.itad_destruction.length + 1}`,
                    lot_id: newDriveLot.trim() || "KC-MH-2609-ITAD",
                    drive_serial: newDriveSerial.trim().toUpperCase(),
                    media_type: "Enterprise HDD / SSD",
                    sanitization_method: newDriveMethod,
                    destroyed_at: new Date().toISOString(),
                    verified_by: data.recycler_id,
                  },
                ];
                setNewDriveSerial("");
                setNewDriveLot("");
                persistUpdate({ itad_destruction: next }, "ITAD drive destruction logged.");
              }}
              className="bg-purple-700 hover:bg-purple-600 text-white font-bold px-3 py-1.5 rounded-lg flex items-center justify-center space-x-1"
            >
              <Plus className="w-3.5 h-3.5" />
              <span>Log Drive & Cert</span>
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
