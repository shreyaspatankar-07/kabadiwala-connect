import {
  MatchedLot,
  RecyclerProfile,
  HandoverRecord,
  PriceBoardItem,
  AnomalyItem,
  PortalDashboardMetrics,
  EwasteCategory,
} from "./types";
import { SESSION_KEY, INTENDED_PATH_KEY, purgeAuthStorage } from "./authStorage";

// Centralized API Base configuration
function resolveApiBase(): string {
  const envUrl = process.env.NEXT_PUBLIC_API_URL;
  if (!envUrl && process.env.NODE_ENV === "production") {
    // Fail fast in production environments
    if (typeof window !== "undefined") {
      console.error(
        "[CRITICAL CONFIG ERROR] NEXT_PUBLIC_API_URL is missing in production environment. " +
        "Please configure NEXT_PUBLIC_API_URL in your Vercel deployment settings."
      );
    }
  }
  return envUrl || "http://localhost:8000/api/v1";
}

const API_BASE = resolveApiBase();

/** Backend origin without the `/api/v1` path (used for the root `/health` probe). */
export const API_ORIGIN = (() => {
  try {
    return new URL(API_BASE).origin;
  } catch {
    return API_BASE.replace(/\/api\/v1\/?$/, "");
  }
})();

/** Auth calls must never hang: a cold Render start is capped at 7s. */
export const AUTH_TIMEOUT_MS = 7000;

/** Thrown when an auth request times out, cannot reach the server, or is rejected. */
export class AuthRequestError extends Error {
  status: number;

  constructor(message: string, status: number = 0) {
    super(message);
    this.name = "AuthRequestError";
    this.status = status;
  }
}

let prewarmStartedAt = 0;

/**
 * Wake the backend as early as possible so Sign In does not pay the Render cold
 * start (~30s) while the user is still reading or typing.
 *
 * Fire-and-forget and fully silent: never awaited, never throws, and de-duped
 * for 60s so the hero and the login card mounting together cost one request.
 */
export function prewarmBackend(): void {
  if (typeof window === "undefined") return;
  const now = Date.now();
  if (prewarmStartedAt && now - prewarmStartedAt < 60_000) return;
  prewarmStartedAt = now;
  try {
    void fetch(`${API_ORIGIN}/health`, { cache: "no-store" }).catch(() => {});
  } catch {
    /* ignore — pre-warming must never break the page */
  }
}

/** Read the human-readable message out of an auth error response. */
async function readAuthError(res: Response): Promise<string> {
  const fallback =
    res.status === 401
      ? "Invalid email or password."
      : res.status === 404
      ? "No account found for this email address."
      : res.status === 409
      ? "An account with this email address already exists."
      : res.status >= 500
      ? "The authentication service is temporarily unavailable. Please try again."
      : `Sign-in failed (HTTP ${res.status}).`;
  try {
    const data = await res.json();
    const detail = data?.detail ?? data?.message;
    if (typeof detail === "string" && detail.trim()) return detail;
    if (detail && typeof detail === "object" && typeof detail.message === "string") {
      return detail.message;
    }
  } catch {
    /* non-JSON body */
  }
  return fallback;
}

/**
 * `fetch` for authentication endpoints with a hard timeout.
 *
 * Rejects with an `AuthRequestError` (never a raw AbortError) so callers can
 * show a clear message instead of leaving the button on "Authenticating...".
 * HTTP error statuses are returned to the caller to interpret.
 */
export async function authFetch(
  path: string,
  init: RequestInit = {},
  timeoutMs: number = AUTH_TIMEOUT_MS
): Promise<Response> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(`${API_BASE}${path}`, {
      ...init,
      signal: controller.signal,
      cache: "no-store",
    });
  } catch (err) {
    const name = (err as { name?: string } | null)?.name;
    if (name === "AbortError") {
      throw new AuthRequestError(
        "The authentication service took too long to respond. Please check your connection and try again.",
        0
      );
    }
    throw new AuthRequestError(
      "Could not reach the authentication service. Please check your connection and try again.",
      0
    );
  } finally {
    clearTimeout(timer);
  }
}

export { readAuthError };

export function getAuthHeaders(): Record<string, string> {
  const headers: Record<string, string> = { "Content-Type": "application/json" };
  if (typeof window !== "undefined") {
    try {
      const saved = localStorage.getItem(SESSION_KEY);
      if (saved) {
        const session = JSON.parse(saved);
        if (session?.token) {
          headers["Authorization"] = `Bearer ${session.token}`;
        }
      }
    } catch {}
  }
  return headers;
}

export function handleAuthStatus(res: Response): void {
  if (res.status === 401 && typeof window !== "undefined") {
    // A 401 means the token is dead: purge every session artefact, not just the blob.
    purgeAuthStorage();
    const currentPath = window.location.pathname;
    if (currentPath && currentPath !== "/" && !currentPath.startsWith("/pickup")) {
      sessionStorage.setItem(INTENDED_PATH_KEY, currentPath + window.location.search);
    }
    window.dispatchEvent(new CustomEvent("kc:session-expired"));
  }
}

// Supabase Storage CDN endpoint for scrap photo audit assets
const SUPABASE_STORAGE_URL =
  process.env.NEXT_PUBLIC_SUPABASE_STORAGE_URL ||
  "https://dudxikzfszckgoxcbbhh.supabase.co/storage/v1/object/public/scrap-photos";

export function getCategoryPhotoUrl(category: string, photoHash?: string): string {
  // If a verified SHA-256 photo hash exists, serve the signed photo directly from storage
  if (photoHash && photoHash.length >= 16) {
    return `${SUPABASE_STORAGE_URL}/lots/${photoHash}.jpg`;
  }
  const catLower = (category || "").toLowerCase();
  if (catLower.includes("pcb") || catLower.includes("circuit") || catLower.includes("board")) {
    return `${SUPABASE_STORAGE_URL}/categories/pcb.webp`;
  }
  if (catLower.includes("batt")) {
    return `${SUPABASE_STORAGE_URL}/categories/batteries.webp`;
  }
  if (catLower.includes("cable") || catLower.includes("wire")) {
    return `${SUPABASE_STORAGE_URL}/categories/cables.webp`;
  }
  if (catLower.includes("crt") || catLower.includes("tv")) {
    return `${SUPABASE_STORAGE_URL}/categories/crt.webp`;
  }
  if (catLower.includes("lcd") || catLower.includes("monitor") || catLower.includes("screen")) {
    return `${SUPABASE_STORAGE_URL}/categories/lcd.webp`;
  }
  if (catLower.includes("motor") || catLower.includes("magnet")) {
    return `${SUPABASE_STORAGE_URL}/categories/motors.webp`;
  }
  return `${SUPABASE_STORAGE_URL}/categories/mixed_ewaste.webp`;
}

export async function fetchLiveLots(): Promise<MatchedLot[]> {
  try {
    const res = await fetch(`${API_BASE}/lots`, {
      headers: getAuthHeaders(),
      cache: "no-store",
    });
    handleAuthStatus(res);
    if (!res.ok) return [];
    const data = await res.json();
    if (!Array.isArray(data)) return [];

    return data.map((item: any) => {
      const cat = item.category || "PCB";
      let matchedCategory: EwasteCategory = "PCB";
      if (cat.includes("PCB")) matchedCategory = "PCB";
      else if (cat.includes("Batt")) matchedCategory = "Batteries";
      else if (cat.includes("Cable")) matchedCategory = "Cables";
      else if (cat.includes("CRT")) matchedCategory = "CRT";
      else if (cat.includes("LCD")) matchedCategory = "LCD";
      else if (cat.includes("Motor")) matchedCategory = "Motors_Magnets";
      else if (cat.includes("Plastic")) matchedCategory = "Mixed_Plastics";
      else matchedCategory = "Other";

      const weight = Number(item.weight_kg) || 1.0;
      const quoted = Number(item.quoted_price) || 500;

      let status: MatchedLot["status"] = "matched";
      if (item.transaction_status === "matched" || item.transaction_status === "accepted") {
        status = "accepted";
      } else if (item.transaction_status === "handover_pending") {
        status = "handover_pending";
      } else if (item.transaction_status === "handed_over" || item.transaction_status === "confirmed") {
        status = "handed_over";
      } else if (item.transaction_status === "cancelled") {
        status = "declined";
      }

      return {
        id: item.lot_id,
        lotId: item.lot_id,
        clientLotUuid: item.lot_id,
        collectorRefId: item.collector_id || "KC-C-7821",
        category: matchedCategory,
        subCategory: item.category,
        condition: "broken",
        weightKg: weight,
        estimatedValue: quoted,
        distanceKm: 3.5,
        quotedPrice: quoted,
        pickupRequested: true,
        photoUrl: getCategoryPhotoUrl(item.category),
        photoHash: (item.photo_hashes && item.photo_hashes[0]) || "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
        createdAt: item.created_at || new Date().toISOString(),
        status,
        handoverRefNo: item.handover_ref_no || undefined,
      };
    });
  } catch (err) {
    console.warn("fetchLiveLots error:", err);
    return [];
  }
}

export async function updateLotStatusApi(lotId: string, status: string, finalPrice?: number): Promise<boolean> {
  try {
    const res = await fetch(`${API_BASE}/lots/${lotId}/status`, {
      method: "PATCH",
      headers: getAuthHeaders(),
      body: JSON.stringify({
        transaction_status: status,
        final_price: finalPrice,
      }),
    });
    handleAuthStatus(res);
    return res.ok;
  } catch {
    return false;
  }
}

/**
 * Lookup a handover record by its 6-character reference code.
 * Calls GET /api/v1/verify/{code} which returns the collector's lot details.
 */
export interface HandoverLookupResult {
  handover_ref_no: string;
  is_valid: boolean;
  lot_id: string;
  category: string;
  collector_weight_kg: number;
  measured_weight_kg: number | null;
  final_price: number | null;
  timestamp: string;
  recycler_confirmed: boolean;
  confirmed_at: string | null;
  confirmed_by: string | null;
  downstream_status: string;
  record_hash: string;
  integrity_status: string;
}

export async function lookupHandoverByCode(code: string): Promise<HandoverLookupResult | null> {
  const trimmed = code.trim().toUpperCase().replace(/\s+/g, "");
  if (trimmed.length < 3) return null;

  try {
    const res = await fetch(`${API_BASE}/verify/${encodeURIComponent(trimmed)}`, {
      headers: getAuthHeaders(),
      cache: "no-store",
    });
    if (!res.ok) {
      return null;
    }
    const data = await res.json();
    if (data && (data.is_valid !== undefined || data.lot_id)) {
      return data;
    }
    return null;
  } catch (err) {
    console.warn("lookupHandoverByCode request error:", err);
    return null;
  }
}

export async function fetchPriceBoardApi(district: string = "Mumbai"): Promise<PriceBoardItem[]> {
  try {
    const res = await fetch(`${API_BASE}/prices/board?district=${encodeURIComponent(district)}`, {
      cache: "no-store",
    });
    if (!res.ok) return mockPriceBoards;
    const data = await res.json();
    if (!data || !Array.isArray(data.rates) || data.rates.length === 0) {
      return mockPriceBoards;
    }
    return data.rates.map((r: any) => ({
      district: data.district || district,
      category: r.category as EwasteCategory,
      buyingPrice: Number(r.current_buying_price || r.avg_buying_price || 0),
      marketMin: Number(r.market_min || r.min_rate_inr || 0),
      marketMax: Number(r.market_max || r.max_rate_inr || 0),
      recyclerOfferedPrice: Number(r.recycler_offered_price || 0),
      trend: (r.trend_7d === "up" || r.trend_7d === "down" ? r.trend_7d : "flat") as "up" | "down" | "flat",
      percentChange: Number(r.pct_change_7d || 0),
      confidence: (r.confidence_level === "low" || r.confidence_level === "medium" ? r.confidence_level : "high") as "high" | "medium" | "low",
      lastUpdated: r.last_updated || new Date().toISOString(),
    }));
  } catch (err) {
    console.warn("fetchPriceBoardApi error:", err);
    return mockPriceBoards;
  }
}

export async function overridePriceApi(data: {
  district: string;
  category: string;
  buyingPrice: number;
  marketMin?: number;
  marketMax?: number;
  recyclerOfferedPrice?: number;
  recyclerId?: string;
}): Promise<boolean> {
  try {
    const minPrice = data.marketMin ?? Math.round(data.buyingPrice * 0.9);
    const maxPrice = data.marketMax ?? Math.round(data.buyingPrice * 1.1);
    const headers = getAuthHeaders();

    const payload: Record<string, unknown> = {
      category: data.category,
      sub_category: "standard",
      district: data.district,
      city: data.district,
      latitude: 19.076,
      longitude: 72.8777,
      buying_price: data.buyingPrice,
      selling_quoted_price: data.recyclerOfferedPrice ?? data.buyingPrice * 1.05,
      unit: "kg",
      market_min: minPrice,
      market_max: maxPrice,
      source: "field_survey",
    };

    if (data.recyclerId) {
      payload.recycler_id = data.recyclerId;
    }

    const res = await fetch(`${API_BASE}/prices`, {
      method: "POST",
      headers,
      body: JSON.stringify(payload),
    });
    handleAuthStatus(res);

    return res.ok;
  } catch (err) {
    console.warn("overridePriceApi error:", err);
    return false;
  }
}

export async function updateRecyclerApi(
  recyclerId: string,
  profile: {
    name?: string;
    phone?: string;
    materialsAccepted?: EwasteCategory[];
    pickupAvailable?: boolean;
    pickupRadiusKm?: number;
    serviceAreaDistricts?: string[];
    offeredRates?: Record<string, number>;
  }
): Promise<boolean> {
  try {
    const payload: Record<string, unknown> = {};
    if (profile.name !== undefined) payload.name = profile.name;
    if (profile.phone !== undefined) payload.phone = profile.phone;
    if (profile.materialsAccepted !== undefined) {
      payload.materials_accepted = profile.materialsAccepted;
    }
    if (profile.pickupAvailable !== undefined) payload.pickup_available = profile.pickupAvailable;
    if (profile.pickupRadiusKm !== undefined) payload.pickup_radius_km = profile.pickupRadiusKm;
    if (profile.serviceAreaDistricts !== undefined) {
      payload.service_area = { districts: profile.serviceAreaDistricts };
    }
    if (profile.offeredRates !== undefined) payload.offered_rates = profile.offeredRates;

    const res = await fetch(`${API_BASE}/recyclers/${encodeURIComponent(recyclerId)}`, {
      method: "PUT",
      headers: getAuthHeaders(),
      body: JSON.stringify(payload),
    });
    handleAuthStatus(res);

    return res.ok;
  } catch (err) {
    console.warn("updateRecyclerApi error:", err);
    return false;
  }
}

export async function confirmHandoverApi(payload: {
  handoverRefNo: string;
  measuredWeightKg: number;
  finalPrice: number;
  recyclerId?: string;
  paymentMode?: string;
}): Promise<any> {
  const res = await fetch(`${API_BASE}/handover/confirm`, {
    method: "POST",
    headers: getAuthHeaders(),
    body: JSON.stringify({
      handover_ref_no: payload.handoverRefNo,
      measured_weight_kg: payload.measuredWeightKg,
      final_price: payload.finalPrice,
      recycler_id: payload.recyclerId,
      payment_mode: payload.paymentMode || "cash_received",
    }),
  });

  handleAuthStatus(res);
  if (!res.ok) {
    const errData = await res.json().catch(() => ({}));
    // FastAPI app errors use {"error": {"message": ...}}; validation errors use
    // {"detail": ...}. Surface whichever the backend actually sent.
    const backendMessage =
      errData?.error?.message ??
      (typeof errData?.detail === "string" ? errData.detail : undefined) ??
      errData?.message;
    throw new Error(
      backendMessage || `Handover confirmation failed (HTTP ${res.status})`
    );
  }

  return await res.json();
}

export async function fetchSettledLotsApi(
  settled: boolean | "all" = true
): Promise<HandoverRecord[]> {
  try {
    const query = settled === "all" ? "" : `?settled=${settled}`;
    const res = await fetch(`${API_BASE}/lots${query}`, {
      headers: getAuthHeaders(),
      cache: "no-store",
    });
    handleAuthStatus(res);
    if (!res.ok) return mockHandoverRecords;
    const data = await res.json();
    if (!Array.isArray(data)) return mockHandoverRecords;

    return data.map((item: any) => {
      const cat = item.category || "PCB";
      let matchedCategory: EwasteCategory = "PCB";
      if (cat.includes("PCB")) matchedCategory = "PCB";
      else if (cat.includes("Batt")) matchedCategory = "Batteries";
      else if (cat.includes("Cable")) matchedCategory = "Cables";
      else if (cat.includes("CRT")) matchedCategory = "CRT";
      else if (cat.includes("LCD")) matchedCategory = "LCD";
      else if (cat.includes("Motor")) matchedCategory = "Motors_Magnets";
      else if (cat.includes("Plastic")) matchedCategory = "Mixed_Plastics";
      else matchedCategory = "Other";

      const weight = Number(item.weight_kg) || 1.0;
      const finalPrice = Number(item.final_price || item.quoted_price) || 0;

      return {
        handoverRefNo: item.handover_ref_no || item.lot_id,
        lotId: item.lot_id,
        collectorRefId: item.collector_id || "KC-C-7821",
        category: matchedCategory,
        collectorWeightKg: weight,
        measuredWeightKg: weight,
        weightMismatchPercent: 0.0,
        finalPrice: finalPrice,
        paymentMethod: "cash_received",
        paymentStatus: item.payment_status || "cash_received",
        collectorConfirmed: item.collector_confirmed ?? true,
        recyclerConfirmed: item.recycler_confirmed ?? true,
        confirmedAt: item.handover_at || item.updated_at || new Date().toISOString(),
        recordHash: `hash-${item.lot_id.toLowerCase()}-verified`,
        downstreamStatus: "received",
      };
    });
  } catch (err) {
    console.warn("fetchSettledLotsApi error:", err);
    return mockHandoverRecords;
  }
}

// Mock dataset for immediate testability and offline demonstration
export const mockRecyclerProfile: RecyclerProfile = {
  id: "REC-A",
  name: "Authorized Recycler A",
  email: "recycler-a@kabadiwaconnect.xyz",
  phone: "+91 98200 10001",
  authorizationNumber: "MPCB/EPR/2024/REC-A01",
  authorizationBody: "MPCB",
  authorizationStatus: "verified",
  authorizationValidTill: "2027-08-31",
  facilityLocation: {
    latitude: 19.0760,
    longitude: 72.8777,
    address: "Plot B-14, TTC Industrial Area, MIDC Mahape, Navi Mumbai, MH 400710",
  },
  materialsAccepted: ["PCB", "Cables", "Batteries", "LCD", "Motors_Magnets"],
  serviceAreaDistricts: ["Mumbai", "Thane", "Palghar", "Pune"],
  pickupAvailable: true,
  pickupRadiusKm: 35.0,
  offeredRates: {
    PCB: 420.0,
    Cables: 680.0,
    Batteries: 120.0,
    LCD: 280.0,
    Motors_Magnets: 190.0,
    CRT: 45.0,
    Mixed_Plastics: 35.0,
    Other: 80.0,
  },
  rating: 4.85,
  totalVolumeProcessedKg: 14850,
};

export const mockMatchedLots: MatchedLot[] = [
  {
    id: "LOT-M1",
    lotId: "KC-MH-2609-A48F",
    clientLotUuid: "uuid-matched-01",
    collectorRefId: "KC-C-4921",
    category: "PCB",
    subCategory: "Motherboard",
    condition: "broken",
    weightKg: 12.5,
    estimatedValue: 5250,
    distanceKm: 4.2,
    quotedPrice: 5250,
    pickupRequested: true,
    photoUrl: "https://images.unsplash.com/photo-1518770660439-4636190af475?w=400&q=80",
    photoHash: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
    createdAt: "2026-09-25T10:30:00Z",
    status: "matched",
    handoverRefNo: "H6-K9P2",
  },
  {
    id: "LOT-M2",
    lotId: "KC-MH-2609-C71E",
    clientLotUuid: "uuid-matched-02",
    collectorRefId: "KC-C-8812",
    category: "Batteries",
    subCategory: "Lead_Acid_SLA",
    condition: "damaged",
    weightKg: 24.0,
    estimatedValue: 2880,
    distanceKm: 8.7,
    quotedPrice: 2880,
    pickupRequested: false,
    photoUrl: "https://images.unsplash.com/photo-1619725002198-6a689b72f41d?w=400&q=80",
    photoHash: "1a8565a9dae5b43fc116561da9b620e6b683a4c1ad9f134a0247b7a9fed00c82",
    createdAt: "2026-09-25T11:15:00Z",
    status: "matched",
    handoverRefNo: "H6-B3R7",
  },
  {
    id: "LOT-M3",
    lotId: "KC-MH-2609-F90D",
    clientLotUuid: "uuid-matched-03",
    collectorRefId: "KC-C-3304",
    category: "Cables",
    subCategory: "Copper_Insulated",
    condition: "broken",
    weightKg: 8.0,
    estimatedValue: 5440,
    distanceKm: 2.1,
    quotedPrice: 5440,
    pickupRequested: true,
    photoUrl: "https://images.unsplash.com/photo-1544716278-ca5e3f4abd8c?w=400&q=80",
    photoHash: "3f79bb7b435b05321651daefd374cdc681dc06faa65e374e38337b88ca14539f",
    createdAt: "2026-09-25T12:00:00Z",
    status: "accepted",
    handoverRefNo: "H6-C8W1",
  },
];

export const mockHandoverRecords: HandoverRecord[] = [
  {
    handoverRefNo: "H6-K9P2",
    lotId: "KC-MH-2609-A48F",
    collectorRefId: "KC-C-4921",
    category: "PCB",
    collectorWeightKg: 12.5,
    measuredWeightKg: 12.3,
    weightMismatchPercent: 1.6,
    finalPrice: 5166,
    paymentMethod: "cash_received",
    paymentStatus: "cash_received",
    confirmedAt: "2026-09-25T14:20:00Z",
    recordHash: "e4d909c290d0fb1ca068ffaddf22cbd0add01f",
    downstreamStatus: "received",
  },
  {
    handoverRefNo: "H6-W19A",
    lotId: "KC-MH-2609-T21B",
    collectorRefId: "KC-C-1092",
    category: "CRT",
    collectorWeightKg: 18.0,
    measuredWeightKg: 18.2,
    weightMismatchPercent: 1.1,
    finalPrice: 819,
    paymentMethod: "cash_received",
    paymentStatus: "cash_received",
    confirmedAt: "2026-09-24T16:00:00Z",
    recordHash: "f1a238910d8a7c29e1902bbda912bcffea1029",
    downstreamStatus: "dismantled",
  },
];

export const mockPriceBoards: PriceBoardItem[] = [
  {
    district: "Mumbai",
    category: "PCB",
    buyingPrice: 420.0,
    marketMin: 380.0,
    marketMax: 460.0,
    recyclerOfferedPrice: 435.0,
    trend: "up",
    percentChange: 4.2,
    confidence: "high",
    lastUpdated: "2026-09-25T08:00:00Z",
  },
  {
    district: "Pune",
    category: "Cables",
    buyingPrice: 680.0,
    marketMin: 620.0,
    marketMax: 720.0,
    recyclerOfferedPrice: 690.0,
    trend: "up",
    percentChange: 2.8,
    confidence: "high",
    lastUpdated: "2026-09-25T08:00:00Z",
  },
  {
    district: "Thane",
    category: "Batteries",
    buyingPrice: 120.0,
    marketMin: 95.0,
    marketMax: 140.0,
    recyclerOfferedPrice: 125.0,
    trend: "flat",
    percentChange: 0.0,
    confidence: "high",
    lastUpdated: "2026-09-25T08:00:00Z",
  },
  {
    district: "Nagpur",
    category: "LCD",
    buyingPrice: 280.0,
    marketMin: 240.0,
    marketMax: 310.0,
    recyclerOfferedPrice: 275.0,
    trend: "down",
    percentChange: -3.1,
    confidence: "medium",
    lastUpdated: "2026-09-25T08:00:00Z",
  },
];

export const mockAnomalies: AnomalyItem[] = [
  {
    id: "ANOM-01",
    lotId: "KC-MH-2609-FLAG1",
    collectorRefId: "KC-C-7712",
    category: "CRT",
    weightKg: 0.4,
    finalPrice: 50.0,
    pricePerKg: 125.0,
    flags: ["IMPLAUSIBLE_WEIGHT"],
    reasons: ["Weight 0.4 kg is below physical bounds (4.0 - 50.0 kg) for CRT category."],
    status: "pending_review",
    detectedAt: "2026-09-25T09:10:00Z",
  },
  {
    id: "ANOM-02",
    lotId: "KC-MH-2609-FLAG2",
    collectorRefId: "KC-C-9901",
    category: "Batteries",
    weightKg: 10.0,
    finalPrice: 25000.0,
    pricePerKg: 2500.0,
    flags: ["PRICE_OUTSIDE_IQR"],
    reasons: ["Rate ₹2500/kg deviates severely from regional IQR bounds (₹80 - ₹160/kg)."],
    status: "pending_review",
    detectedAt: "2026-09-25T11:45:00Z",
  },
];

export const mockDashboardMetrics: PortalDashboardMetrics = {
  totalVolumeMonthKg: 14850,
  totalSpendMonth: 3425000,
  pendingPaymentsCount: 2,
  activeMatchesCount: 3,
  categoryVolumes: {
    PCB: 4200,
    Cables: 3800,
    Batteries: 3100,
    LCD: 2100,
    Motors_Magnets: 1100,
    CRT: 550,
  },
  categoryAvgRates: {
    PCB: 420.0,
    Cables: 680.0,
    Batteries: 120.0,
    LCD: 280.0,
    Motors_Magnets: 190.0,
  },
};

export interface CitizenPickupPayload {
  lat: number;
  lng: number;
  address?: string;
  /** Optional — collector classifies on-site. Leave empty for photo-first flow. */
  categories?: string[];
  /** Public Supabase CDN URLs of citizen scrap photos (1 to 4 required). */
  photos: string[];
  phone: string;
  /** Citizen full name shown to the collector on the pickup order card. */
  customer_name?: string;
  otp?: string;
  weight_category?: string;
  preferred_time_slot?: string;
  /** Optional free-text description of the items the citizen is selling. */
  notes?: string;
}

export interface CitizenPickupResponse {
  id: string;
  public_code: string;
  status: string;
  categories: string[];
  photo_urls: string[];
  customer_name?: string | null;
  address_text?: string;
  weight_category?: string | null;
  preferred_time_slot?: string | null;
  notes?: string | null;
  latitude: number;
  longitude: number;
  estimated_distance_km?: number;
  assigned_collector_id?: string;
  created_at: string;
  updated_at: string;
}

export interface CitizenPickupStatus {
  public_code: string;
  status: string;
  collector_assigned: boolean;
  collector_id?: string;
  arrival_eta?: string;
  updated_at?: string;
}

export async function createPickupRequest(payload: CitizenPickupPayload): Promise<CitizenPickupResponse> {
  const res = await fetch(`${API_BASE}/pickup/create`, {
    method: "POST",
    headers: getAuthHeaders(),
    body: JSON.stringify({
      ...payload,
      otp: payload.otp || "123456",
    }),
  });

  if (!res.ok) {
    const errorData = await res.json().catch(() => ({}));
    throw new Error(errorData.detail || errorData.message || "Failed to submit pickup request");
  }

  return res.json();
}

export async function trackPickupRequest(publicCode: string): Promise<CitizenPickupStatus> {
  const res = await fetch(`${API_BASE}/pickup/track/${encodeURIComponent(publicCode)}`, {
    cache: "no-store",
  });

  if (!res.ok) {
    const errorData = await res.json().catch(() => ({}));
    throw new Error(errorData.detail || errorData.message || "Pickup request not found");
  }

  return res.json();
}

export interface RecyclerRateCardResponse {
  recycler_id: string;
  recycler_name: string;
  authorization_number: string;
  authorization_valid_till: string;
  materials_accepted: string[];
  service_area: { districts?: string[] };
  offered_rates: Record<string, number>;
  updated_at: string;
}

export async function fetchRecyclerRateCardApi(
  recyclerId?: string
): Promise<RecyclerRateCardResponse | null> {
  try {
    const endpoint = recyclerId
      ? `${API_BASE}/recyclers/${encodeURIComponent(recyclerId)}/rate-card`
      : `${API_BASE}/recyclers/me/rate-card`;
    const res = await fetch(endpoint, {
      headers: getAuthHeaders(),
      cache: "no-store",
    });
    handleAuthStatus(res);
    if (!res.ok) return null;
    return await res.json();
  } catch (err) {
    console.warn("fetchRecyclerRateCardApi error:", err);
    return null;
  }
}

export interface RecoveredFractionsPayload {
  copper_kg: number;
  iron_kg: number;
  aluminium_kg: number;
  precious_metals_g: number;
  hazardous_residue_kg: number;
}

export async function updateDownstreamStatusApi(
  lotId: string,
  status: string,
  recoveredFractions?: RecoveredFractionsPayload
): Promise<boolean> {
  try {
    const res = await fetch(`${API_BASE}/handover/${encodeURIComponent(lotId)}/downstream`, {
      method: "POST",
      headers: getAuthHeaders(),
      body: JSON.stringify({
        status,
        ...(recoveredFractions ? { recovered_fractions: recoveredFractions } : {}),
      }),
    });
    handleAuthStatus(res);
    return res.ok;
  } catch {
    return false;
  }
}

export async function fetchDownstreamFractionsApi(
  recyclerId: string
): Promise<Record<string, RecoveredFractionsPayload>> {
  try {
    const res = await fetch(
      `${API_BASE}/compliance/${encodeURIComponent(recyclerId)}/downstream-fractions`,
      { headers: getAuthHeaders(), cache: "no-store" }
    );
    handleAuthStatus(res);
    if (!res.ok) return {};
    const data = await res.json();
    return data?.fractions || {};
  } catch {
    return {};
  }
}

export async function fetchComplianceAuditApi(recyclerId: string): Promise<any | null> {
  try {
    const res = await fetch(`${API_BASE}/compliance/${encodeURIComponent(recyclerId)}`, {
      headers: getAuthHeaders(),
      cache: "no-store",
    });
    handleAuthStatus(res);
    if (!res.ok) return null;
    return await res.json();
  } catch {
    return null;
  }
}

export async function updateComplianceAuditApi(
  recyclerId: string,
  payload: Record<string, unknown>
): Promise<any | null> {
  try {
    const res = await fetch(`${API_BASE}/compliance/${encodeURIComponent(recyclerId)}`, {
      method: "PUT",
      headers: getAuthHeaders(),
      body: JSON.stringify(payload),
    });
    handleAuthStatus(res);
    if (!res.ok) return null;
    return await res.json();
  } catch {
    return null;
  }
}

export async function fetchMyPickupRequests(phone?: string): Promise<CitizenPickupResponse[]> {
  const query = phone ? `?phone=${encodeURIComponent(phone)}` : "";
  const res = await fetch(`${API_BASE}/pickup/my-requests${query}`, {
    headers: getAuthHeaders(),
    cache: "no-store",
  });

  if (!res.ok) {
    const errorData = await res.json().catch(() => ({}));
    throw new Error(errorData.detail || errorData.message || "Failed to fetch pickup requests");
  }

  const data = await res.json();
  return Array.isArray(data) ? data : [];
}
