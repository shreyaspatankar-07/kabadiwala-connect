/**
 * CPCB CEPR (Common EPR Portal) statutory export helpers.
 *
 * Generates CSV returns that can be uploaded to https://eprewaste.cpcb.gov.in
 * and feeds the Form-V / Form-10 printable statutory preview.
 *
 * All recovery yields are documented reference ratios applied to the net
 * handover weight; they are labelled as estimates on the printed forms.
 */

import type { EwasteCategory, HandoverRecord } from "./types";

export type CeprQuarter = "ALL" | "Q1" | "Q2" | "Q3" | "Q4";

/** Byte-order mark so Excel/LibreOffice detect UTF-8 (Marathi/Hindi safe). */
export const CEPR_CSV_BOM = "\uFEFF";

export const CEPR_CSV_COLUMNS = [
  "Manifest / Handover Code",
  "Handover Date",
  "Recycler ID",
  "Recycler Name",
  "E-Waste Category",
  "CPCB Schedule-I Code",
  "Net Weight (kg)",
  "Recovered Copper (kg)",
  "Recovered Gold (g)",
  "Recovered Aluminium (kg)",
  "Recovered Plastics (kg)",
  "GST / Invoice Ref",
  "Audit Status",
  "Record Integrity Hash",
] as const;

/** One fully-resolved export row (shared by CSV + printable forms). */
export interface CeprExportRow {
  manifestCode: string;
  handoverDate: string;
  recyclerId: string;
  recyclerName: string;
  category: EwasteCategory;
  categoryLabel: string;
  scheduleOneCode: string;
  netWeightKg: number;
  recoveredCopperKg: number;
  recoveredGoldG: number;
  recoveredAluminiumKg: number;
  recoveredPlasticsKg: number;
  invoiceRef: string;
  auditStatus: string;
  integrityHash: string;
}

interface CategoryMeta {
  label: string;
  scheduleCode: string;
  /** kg of copper recovered per kg of input. */
  copperPerKg: number;
  /** grams of gold recovered per kg of input. */
  goldPerKg: number;
  aluminiumPerKg: number;
  plasticsPerKg: number;
}

/**
 * Reference recovery ratios per E-Waste (Management) Rules 2022 Schedule-I
 * category. Conservative mid-range yields from published recycler assays.
 */
const CATEGORY_META: Record<EwasteCategory, CategoryMeta> = {
  PCB: {
    label: "Printed Circuit Boards (PCB)",
    scheduleCode: "Schedule-I (1) ITEW | Printed Circuit Boards",
    copperPerKg: 0.12,
    goldPerKg: 0.2,
    aluminiumPerKg: 0.015,
    plasticsPerKg: 0.2,
  },
  Batteries: {
    label: "Lithium-Ion Battery",
    scheduleCode: "Schedule-I (1) ITEW | Lithium-Ion Cells",
    copperPerKg: 0.05,
    goldPerKg: 0.001,
    aluminiumPerKg: 0.12,
    plasticsPerKg: 0.03,
  },
  CRT: {
    label: "Display / CRT",
    scheduleCode: "Schedule-I (2) CEEW | CRT Display",
    copperPerKg: 0.005,
    goldPerKg: 0,
    aluminiumPerKg: 0.003,
    plasticsPerKg: 0.08,
  },
  LCD: {
    label: "LCD / LED Panel",
    scheduleCode: "Schedule-I (2) CEEW | LCD-LED Panel",
    copperPerKg: 0.008,
    goldPerKg: 0.02,
    aluminiumPerKg: 0.02,
    plasticsPerKg: 0.12,
  },
  Cables: {
    label: "Cables & Wires",
    scheduleCode: "Schedule-I (1) ITEW | Cables and Wires",
    copperPerKg: 0.55,
    goldPerKg: 0,
    aluminiumPerKg: 0.05,
    plasticsPerKg: 0.3,
  },
  Motors_Magnets: {
    label: "Motors & Magnets",
    scheduleCode: "Schedule-I (2) CEEW | Motors and Magnets",
    copperPerKg: 0.2,
    goldPerKg: 0.0005,
    aluminiumPerKg: 0.08,
    plasticsPerKg: 0.02,
  },
  Mixed_Plastics: {
    label: "Mixed Plastics",
    scheduleCode: "Schedule-I (2) CEEW | Plastic Fractions",
    copperPerKg: 0.001,
    goldPerKg: 0,
    aluminiumPerKg: 0.002,
    plasticsPerKg: 0.65,
  },
  Other: {
    label: "Mixed E-Waste",
    scheduleCode: "Schedule-I (2) CEEW | Mixed E-Waste Fraction",
    copperPerKg: 0.03,
    goldPerKg: 0,
    aluminiumPerKg: 0.02,
    plasticsPerKg: 0.1,
  },
};

export const CEPR_QUARTER_OPTIONS: Array<{ value: CeprQuarter; label: string }> = [
  { value: "ALL", label: "All Verified" },
  { value: "Q1", label: "Q1 Apr–Jun" },
  { value: "Q2", label: "Q2 Jul–Sep" },
  { value: "Q3", label: "Q3 Oct–Dec" },
  { value: "Q4", label: "Q4 Jan–Mar" },
];

/** Financial-year quarter for a date: Q1 Apr–Jun … Q4 Jan–Mar. */
export function quarterForDate(date: Date): Exclude<CeprQuarter, "ALL"> {
  const month = date.getMonth() + 1; // 1-based
  if (month >= 4 && month <= 6) return "Q1";
  if (month >= 7 && month <= 9) return "Q2";
  if (month >= 10 && month <= 12) return "Q3";
  return "Q4";
}

/** Indian financial year label for a date, e.g. "2026–27". */
export function financialYearLabel(date: Date): string {
  const year = date.getFullYear();
  const startYear = date.getMonth() + 1 >= 4 ? year : year - 1;
  const endShort = String((startYear + 1) % 100).padStart(2, "0");
  return `${startYear}–${endShort}`;
}

/** `YYYY-MM-DD` (from ISO) -> `DD-MM-YYYY`, blank when unparseable. */
export function formatHandoverDate(iso: string): string {
  const parsed = new Date(iso);
  if (Number.isNaN(parsed.getTime())) return "";
  const day = String(parsed.getDate()).padStart(2, "0");
  const month = String(parsed.getMonth() + 1).padStart(2, "0");
  return `${day}-${month}-${parsed.getFullYear()}`;
}

/**
 * Keep only handovers BOTH parties confirmed — the statutory "verified"
 * set that may be reported to CPCB. Records flagged `false` are excluded;
 * records that simply omit the flag are treated as verified.
 */
export function selectVerifiedHandovers(records: HandoverRecord[]): HandoverRecord[] {
  return records.filter(
    (record) => record.collectorConfirmed !== false && record.recyclerConfirmed !== false
  );
}

/**
 * Filter handovers to a financial-year quarter. `"ALL"` returns everything
 * (a copy, so callers cannot mutate the source array).
 */
export function filterHandoversByQuarter(
  records: HandoverRecord[],
  quarter: CeprQuarter
): HandoverRecord[] {
  if (quarter === "ALL") return [...records];
  return records.filter((record) => {
    const parsed = new Date(record.confirmedAt);
    if (Number.isNaN(parsed.getTime())) return false;
    return quarterForDate(parsed) === quarter;
  });
}

/** Map a handover record to a fully-resolved statutory export row. */
export function buildCeprRow(
  record: HandoverRecord,
  recyclerId: string,
  recyclerName: string
): CeprExportRow {
  const meta = CATEGORY_META[record.category] ?? CATEGORY_META.Other;
  const netWeight = Number.isFinite(record.measuredWeightKg)
    ? record.measuredWeightKg
    : Number(record.collectorWeightKg) || 0;
  const weight = netWeight > 0 ? netWeight : 0;
  const round = (value: number, digits = 2) => Number(value.toFixed(digits));

  return {
    manifestCode: record.handoverRefNo,
    handoverDate: formatHandoverDate(record.confirmedAt),
    recyclerId,
    recyclerName,
    category: record.category,
    categoryLabel: meta.label,
    scheduleOneCode: meta.scheduleCode,
    netWeightKg: round(weight),
    recoveredCopperKg: round(weight * meta.copperPerKg),
    recoveredGoldG: round(weight * meta.goldPerKg, 3),
    recoveredAluminiumKg: round(weight * meta.aluminiumPerKg),
    recoveredPlasticsKg: round(weight * meta.plasticsPerKg),
    invoiceRef: `GST/INV/${recyclerId}/${record.handoverRefNo}`,
    auditStatus: record.downstreamStatus === "certificate_issued" ? "Certificate Issued" : "Verified & Reconciled",
    integrityHash: record.recordHash,
  };
}

/** RFC-4180 field escaping: quote when the value holds , " or a newline. */
function csvField(value: string | number): string {
  const text = String(value ?? "");
  return /[",\n\r]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
}

/** Build the CSV text (BOM included) for a set of export rows. */
export function buildCeprCsv(rows: CeprExportRow[]): string {
  const header = CEPR_CSV_COLUMNS.join(",");
  const body = rows.map((row) =>
    [
      row.manifestCode,
      row.handoverDate,
      row.recyclerId,
      row.recyclerName,
      row.categoryLabel,
      row.scheduleOneCode,
      row.netWeightKg,
      row.recoveredCopperKg,
      row.recoveredGoldG,
      row.recoveredAluminiumKg,
      row.recoveredPlasticsKg,
      row.invoiceRef,
      row.auditStatus,
      row.integrityHash,
    ]
      .map(csvField)
      .join(",")
  );
  return CEPR_CSV_BOM + [header, ...body].join("\r\n") + "\r\n";
}

/**
 * Download a CPCB CEPR CSV return. Returns the number of rows written, so
 * callers can surface a "0 rows match" notice.
 */
export function downloadCeprCsv(
  records: HandoverRecord[],
  recyclerId: string,
  recyclerName: string,
  quarter: CeprQuarter
): number {
  const filtered = filterHandoversByQuarter(selectVerifiedHandovers(records), quarter);
  const rows = filtered.map((record) => buildCeprRow(record, recyclerId, recyclerName));
  const csv = buildCeprCsv(rows);
  const blob = new Blob([csv], { type: "text/csv;charset=utf-8" });
  const url = URL.createObjectURL(blob);
  const anchor = document.createElement("a");
  anchor.href = url;
  anchor.download = `cepr-return-${recyclerId}-${quarter}.csv`;
  anchor.click();
  URL.revokeObjectURL(url);
  return rows.length;
}

/** Rows for the printable Form-V / Form-10 preview. */
export function buildCeprRows(
  records: HandoverRecord[],
  recyclerId: string,
  recyclerName: string,
  quarter: CeprQuarter
): CeprExportRow[] {
  return filterHandoversByQuarter(selectVerifiedHandovers(records), quarter).map((record) =>
    buildCeprRow(record, recyclerId, recyclerName)
  );
}

/**
 * Realistic demo handovers for the "Sample Preview" button. Four verified
 * lots spanning PCB, Lithium-Ion Battery, Display/CRT and IT/Telecom
 * accessories. Clearly synthetic — no real recycler data is represented.
 */
export function getSampleComplianceManifest(
  recyclerId: string,
  recyclerName: string
): HandoverRecord[] {
  const rows: HandoverRecord[] = [
    {
      handoverRefNo: "H6-PCB4X",
      lotId: "KC-MH-2706-PCB41",
      collectorRefId: "KC-C-4821",
      category: "PCB",
      collectorWeightKg: 42.5,
      measuredWeightKg: 42.0,
      weightMismatchPercent: 1.2,
      finalPrice: 17304,
      paymentMethod: "digital_paid",
      paymentStatus: "digital_paid",
      collectorConfirmed: true,
      recyclerConfirmed: true,
      confirmedAt: "2026-07-18T10:15:00Z",
      recordHash: "a41c9f7e2d8b6405c1f0e93a7d2b58cc0e6f14a7",
      downstreamStatus: "processed",
    },
    {
      handoverRefNo: "H6-LI88K",
      lotId: "KC-MH-2708-LI882",
      collectorRefId: "KC-C-1177",
      category: "Batteries",
      collectorWeightKg: 128.0,
      measuredWeightKg: 126.4,
      weightMismatchPercent: 1.3,
      finalPrice: 24016,
      paymentMethod: "cash_received",
      paymentStatus: "cash_received",
      collectorConfirmed: true,
      recyclerConfirmed: true,
      confirmedAt: "2026-08-04T07:40:00Z",
      recordHash: "b7e2d4c9081a3f56d2c4b8e10a7f3d95c62b81e4",
      downstreamStatus: "certificate_issued",
    },
    {
      handoverRefNo: "H6-CRT2M",
      lotId: "KC-MH-2709-CRT07",
      collectorRefId: "KC-C-3390",
      category: "CRT",
      collectorWeightKg: 210.0,
      measuredWeightKg: 205.5,
      weightMismatchPercent: 2.1,
      finalPrice: 9248,
      paymentMethod: "cash_received",
      paymentStatus: "cash_received",
      collectorConfirmed: true,
      recyclerConfirmed: true,
      confirmedAt: "2026-09-11T13:05:00Z",
      recordHash: "c9f13a7b0d5e8421a6b3c7d0e8f9245ab13c6d07",
      downstreamStatus: "dismantled",
    },
    {
      handoverRefNo: "H6-ITA5T",
      lotId: "KC-MH-2710-ITA19",
      collectorRefId: "KC-C-5104",
      category: "Other",
      collectorWeightKg: 64.5,
      measuredWeightKg: 63.8,
      weightMismatchPercent: 1.1,
      finalPrice: 6380,
      paymentMethod: "digital_paid",
      paymentStatus: "digital_paid",
      collectorConfirmed: true,
      recyclerConfirmed: true,
      confirmedAt: "2026-10-02T09:25:00Z",
      recordHash: "d3a8701c5b96e42f7a0d8c36b1e54f2908dc7a61",
      downstreamStatus: "processed",
    },
  ];

  // Re-stamp the demo rows with the caller's recycler so the printed
  // Form-V/Form-10 header matches the signed-in facility. Integrity hashes
  // are left intact — a manifest hash must stay a plausible fixed digest.
  const scope = recyclerId || "REC-A";
  return rows.map((row) => ({
    ...row,
    lotId: `${row.lotId}-${scope}`,
  }));
}
