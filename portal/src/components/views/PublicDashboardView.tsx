"use client";

import React, { useState, useEffect, useCallback } from "react";
import { useAuth } from "../../context/AuthContext";
import { useLanguage } from "../../context/LanguageContext";
import {
  Truck,
  MapPin,
  Clock,
  Sparkles,
  ShieldCheck,
  CheckCircle2,
  AlertCircle,
  TrendingUp,
  Award,
  Recycle,
  Coins,
  Info,
  Camera,
  Upload,
  RefreshCw,
  Scale,
  X,
  Plus,
} from "lucide-react";
import {
  createPickupRequest,
  fetchMyPickupRequests,
  fetchPriceBoardApi,
  type CitizenPickupResponse,
} from "../../lib/api";
import type { PriceBoardItem } from "../../lib/types";
import { compressScrapImage, uploadScrapPhotoToSupabase } from "../../lib/imageUtils";
import { detectCurrentAddress } from "../../lib/geoUtils";
import { useRealtimeSync } from "../../lib/useRealtimeSync";

interface PhotoEntry {
  id: string;
  file: File;
  preview: string;
  sizeKb: number;
}

interface PickupItem {
  id: string;
  public_code: string;
  status: string;
  categories: string[];
  photo_urls?: string[];
  weight_category?: string | null;
  preferred_time_slot?: string | null;
  notes?: string | null;
  address_text?: string;
  created_at: string;
  collector_name?: string;
  eta?: string;
}

const MAX_PHOTOS = 4;

const WEIGHT_CATEGORIES = [
  { value: "< 5 kg", label: "< 5 kg", hint: "Small bag / 1–2 gadgets" },
  { value: "5–20 kg", label: "5–20 kg", hint: "TV, monitor, laptop lot" },
  { value: "20–50 kg", label: "20–50 kg", hint: "Appliances / office batch" },
  { value: "50+ kg", label: "50+ kg", hint: "Bulk commercial scrap" },
];

const TIME_SLOTS = [
  "Immediate (Next 2 Hours)",
  "Morning (9:00 AM – 12:00 PM)",
  "Afternoon (1:00 PM – 5:00 PM)",
  "Evening (5:00 PM – 8:00 PM)",
];

const CATEGORY_ICONS: Record<string, string> = {
  PCB: "🖥️",
  Batteries: "🔋",
  Cables: "🔌",
  CRT: "📺",
  LCD: "💻",
  Motors_Magnets: "⚙️",
  Plastics: "♻️",
};

function mapResponseToPickupItem(r: CitizenPickupResponse): PickupItem {
  const statusLower = (r.status || "created").toLowerCase();
  let collectorName = "Matching nearest verified collector...";
  let eta = "Dispatching nearby kabadiwala";

  if (statusLower === "accepted" || statusLower === "dispatched") {
    collectorName = r.assigned_collector_id
      ? `Verified Collector (${r.assigned_collector_id.slice(0, 8)})`
      : "Verified Kabadiwala Assigned";
    eta = "Collector en route";
  } else if (statusLower === "arrived") {
    collectorName = "Collector at Doorstep";
    eta = "Weighing on-site";
  } else if (statusLower === "completed") {
    collectorName = "Handover Completed";
    eta = "Delivered & Recorded";
  }

  return {
    id: r.id,
    public_code: r.public_code,
    status: r.status,
    categories:
      r.categories && r.categories.length > 0
        ? r.categories
        : ["On-Site AI Classification"],
    photo_urls: r.photo_urls || [],
    weight_category: r.weight_category,
    preferred_time_slot: r.preferred_time_slot,
    notes: r.notes,
    address_text: r.address_text,
    created_at: r.created_at,
    collector_name: collectorName,
    eta,
  };
}

interface PublicDashboardViewProps {
  activeTab?: string;
  setActiveTab?: (tab: string) => void;
}

const OUTER_TO_INNER: Record<string, "book" | "pickups" | "prices" | "impact"> = {
  citizen_dashboard: "book",
  citizen_pickups: "pickups",
  citizen_prices: "prices",
  citizen_impact: "impact",
};

const INNER_TO_OUTER: Record<string, string> = {
  book: "citizen_dashboard",
  pickups: "citizen_pickups",
  prices: "citizen_prices",
  impact: "citizen_impact",
};

export function PublicDashboardView({
  activeTab: outerTab,
  setActiveTab: setOuterTab,
}: PublicDashboardViewProps) {
  const { user } = useAuth();
  useLanguage();

  const derivedInner: "book" | "pickups" | "prices" | "impact" =
    (outerTab && OUTER_TO_INNER[outerTab]) || "book";

  const [activeTab, setActiveTab] = useState<"book" | "pickups" | "prices" | "impact">(
    derivedInner
  );

  useEffect(() => {
    if (outerTab && OUTER_TO_INNER[outerTab]) {
      setActiveTab(OUTER_TO_INNER[outerTab]);
    }
  }, [outerTab]);

  const handleTabChange = (inner: "book" | "pickups" | "prices" | "impact") => {
    setActiveTab(inner);
    if (setOuterTab) setOuterTab(INNER_TO_OUTER[inner] || "citizen_dashboard");
  };

  // Booking Form State (Photos 1-4 + Weight Category + GPS Address + Phone + Time Slot)
  const [photos, setPhotos] = useState<PhotoEntry[]>([]);
  const [isCompressing, setIsCompressing] = useState<boolean>(false);
  const fileInputRef = React.useRef<HTMLInputElement>(null);

  const [weightCategory, setWeightCategory] = useState<string>("");
  const [lat, setLat] = useState<number | null>(null);
  const [lng, setLng] = useState<number | null>(null);
  const [address, setAddress] = useState<string>("Detecting current location...");
  const [phone, setPhone] = useState<string>(user?.phone || "");
  const [timeSlot, setTimeSlot] = useState<string>("Immediate (Next 2 Hours)");
  const [loading, setLoading] = useState<boolean>(false);
  const [successBooking, setSuccessBooking] = useState<string | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [geoLocating, setGeoLocating] = useState<boolean>(false);
  const [geoSuccess, setGeoSuccess] = useState<boolean>(false);
  const [geoWarning, setGeoWarning] = useState<string | null>(null);

  // Live Bookings & Live Price Board State
  const [myPickups, setMyPickups] = useState<PickupItem[]>([]);
  const [loadingPickups, setLoadingPickups] = useState<boolean>(false);
  const [priceBoard, setPriceBoard] = useState<PriceBoardItem[]>([]);
  const [loadingPrices, setLoadingPrices] = useState<boolean>(false);

  const loadPickups = useCallback(async () => {
    setLoadingPickups(true);
    try {
      const cleanPhone = phone.replace(/[^0-9+]/g, "");
      const list = await fetchMyPickupRequests(cleanPhone.length >= 10 ? cleanPhone : undefined);
      setMyPickups(list.map(mapResponseToPickupItem));
    } catch (err) {
      console.warn("Could not load citizen pickup requests:", err);
    } finally {
      setLoadingPickups(false);
    }
  }, [phone]);

  const loadPriceBoard = useCallback(async () => {
    setLoadingPrices(true);
    try {
      const rates = await fetchPriceBoardApi("Mumbai");
      setPriceBoard(rates);
    } catch (err) {
      console.warn("Could not load price board:", err);
    } finally {
      setLoadingPrices(false);
    }
  }, []);

  const handleGetCurrentLocation = useCallback(async () => {
    setGeoLocating(true);
    setGeoWarning(null);
    setAddress((prev) =>
      prev === "" || prev.startsWith("Live GPS") ? "Detecting current location..." : prev
    );

    try {
      const detected = await detectCurrentAddress();
      setLat(detected.lat);
      setLng(detected.lng);
      setAddress(detected.address);
      setGeoSuccess(true);
    } catch (err: any) {
      setGeoSuccess(false);
      setAddress((prev) => (prev === "Detecting current location..." ? "" : prev));
      setGeoWarning(
        err?.message ||
          "Could not access browser GPS. Please enter your full street address manually."
      );
    } finally {
      setGeoLocating(false);
    }
  }, []);

  useEffect(() => {
    handleGetCurrentLocation();
  }, [handleGetCurrentLocation]);

  useEffect(() => {
    loadPickups();
  }, [loadPickups]);

  useEffect(() => {
    loadPriceBoard();
  }, [loadPriceBoard]);

  // Live Supabase Realtime sync across pickup_requests & prices
  useRealtimeSync({
    tables: ["pickup_requests", "prices"],
    onPickupRequestsChange: (payload) => {
      const row = payload.new as Record<string, any> | undefined;
      if (row && row.id) {
        setMyPickups((prev) =>
          prev.map((item) =>
            item.id === row.id || item.public_code === row.public_code
              ? {
                  ...item,
                  status: row.status || item.status,
                  weight_category: row.weight_category ?? item.weight_category,
                  preferred_time_slot: row.preferred_time_slot ?? item.preferred_time_slot,
                  address_text: row.address_text ?? item.address_text,
                }
              : item
          )
        );
      }
      loadPickups();
    },
    onPricesChange: () => {
      loadPriceBoard();
    },
  });

  const handlePhotoSelect = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const selectedFiles = Array.from(e.target.files || []);
    if (selectedFiles.length === 0) return;

    const remainingSlots = MAX_PHOTOS - photos.length;
    if (remainingSlots <= 0) {
      setErrorMessage(`Maximum ${MAX_PHOTOS} scrap photos allowed per booking.`);
      return;
    }

    const filesToProcess = selectedFiles.slice(0, remainingSlots);
    if (selectedFiles.length > remainingSlots) {
      setErrorMessage(
        `Only ${MAX_PHOTOS} photos are allowed per request. Extra files were skipped.`
      );
    } else {
      setErrorMessage(null);
    }

    setIsCompressing(true);
    try {
      const processed: PhotoEntry[] = [];
      for (const file of filesToProcess) {
        const compressedBlob = await compressScrapImage(file, 800);
        const compressedFile = new File(
          [compressedBlob],
          `scrap_${Date.now()}_${Math.random().toString(36).slice(2, 6)}.webp`,
          { type: compressedBlob.type || "image/webp" }
        );
        processed.push({
          id: `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`,
          file: compressedFile,
          preview: URL.createObjectURL(compressedFile),
          sizeKb: Math.max(1, Math.round(compressedFile.size / 1024)),
        });
      }
      setPhotos((prev) => [...prev, ...processed]);
    } catch (err: any) {
      setErrorMessage(
        err?.message || "Failed to compress image. Please pick another photo."
      );
    } finally {
      setIsCompressing(false);
      if (fileInputRef.current) {
        fileInputRef.current.value = "";
      }
    }
  };

  const handleRemovePhoto = (id: string) => {
    setPhotos((prev) => {
      const target = prev.find((p) => p.id === id);
      if (target) {
        URL.revokeObjectURL(target.preview);
      }
      return prev.filter((p) => p.id !== id);
    });
  };

  const handleBookPickup = async (e: React.FormEvent) => {
    e.preventDefault();
    if (photos.length === 0) {
      setErrorMessage("Please upload 1 to 4 photos of your scrap before submitting.");
      return;
    }
    if (!weightCategory) {
      setErrorMessage("Please select an Estimated Weight Category.");
      return;
    }
    if (!address.trim() || address === "Detecting current location...") {
      setErrorMessage("Please wait for GPS detection or enter your pickup address.");
      return;
    }

    const formattedPhone = phone.replace(/[^0-9+]/g, "");
    if (formattedPhone.length < 10) {
      setErrorMessage("Please enter a valid 10-digit mobile number.");
      return;
    }

    setLoading(true);
    setErrorMessage(null);

    try {
      const uploadedUrls = await Promise.all(
        photos.map((entry, idx) =>
          uploadScrapPhotoToSupabase(entry.file, `citizen_${idx + 1}_${entry.file.name}`)
        )
      );

      const finalLat = lat ?? 19.076;
      const finalLng = lng ?? 72.8777;

      const res = await createPickupRequest({
        lat: finalLat,
        lng: finalLng,
        address: address.trim(),
        categories: [],
        photos: uploadedUrls,
        phone: formattedPhone,
        otp: "123456",
        weight_category: weightCategory,
        preferred_time_slot: timeSlot,
      });

      const createdItem = mapResponseToPickupItem(res);
      setMyPickups((prev) => [
        createdItem,
        ...prev.filter((p) => p.id !== createdItem.id),
      ]);
      setSuccessBooking(res.public_code);
      setPhotos((prev) => {
        prev.forEach((p) => URL.revokeObjectURL(p.preview));
        return [];
      });
      setWeightCategory("");
      loadPickups();
    } catch (err: any) {
      setErrorMessage(
        err?.message || "Failed to upload photos or book pickup. Please try again."
      );
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="space-y-6">
      {/* Citizen Welcome Banner */}
      <div className="bg-gradient-to-r from-emerald-900/60 via-slate-900 to-teal-950 border border-emerald-700/40 rounded-3xl p-6 sm:p-8 shadow-2xl relative overflow-hidden">
        <div className="absolute top-0 right-0 w-80 h-80 bg-emerald-500/10 rounded-full blur-3xl pointer-events-none" />

        <div className="flex flex-col md:flex-row md:items-center justify-between gap-6 relative z-10">
          <div>
            <div className="flex items-center gap-2 mb-2">
              <span className="px-3 py-1 bg-emerald-500/20 text-emerald-300 border border-emerald-500/30 rounded-full text-xs font-black tracking-wide uppercase flex items-center gap-1.5">
                <Sparkles className="w-3.5 h-3.5" />
                Citizen E-Waste Portal
              </span>
              <span className="px-2.5 py-0.5 bg-slate-800 text-slate-300 rounded-full text-xs font-semibold">
                Household Formalization
              </span>
            </div>
            <h1 className="text-2xl sm:text-3xl font-black text-white tracking-tight">
              Welcome, {user?.name || "Citizen"}!
            </h1>
            <p className="text-sm text-slate-300 mt-1 max-w-xl">
              Turn your end-of-life electronics into guaranteed fair cash. Free doorstep pickup by verified local kabadiwalas directly connected to authorized EPR recyclers.
            </p>
          </div>

          {/* Quick Impact Stats */}
          <div className="grid grid-cols-2 sm:grid-cols-3 gap-3 bg-slate-900/80 border border-slate-800 p-4 rounded-2xl">
            <div>
              <div className="text-xs text-slate-400 font-semibold">E-Waste Diverted</div>
              <div className="text-xl font-black text-emerald-400 mt-0.5">18.5 kg</div>
              <div className="text-[10px] text-slate-500">From Landfills</div>
            </div>
            <div>
              <div className="text-xs text-slate-400 font-semibold">Eco-Credits</div>
              <div className="text-xl font-black text-teal-300 mt-0.5">450 pts</div>
              <div className="text-[10px] text-teal-500">₹450 Value</div>
            </div>
            <div className="col-span-2 sm:col-span-1 border-t sm:border-t-0 sm:border-l border-slate-800 pt-2 sm:pt-0 sm:pl-3">
              <div className="text-xs text-slate-400 font-semibold">Active Pickups</div>
              <div className="text-xl font-black text-amber-400 mt-0.5">
                {myPickups.filter((p) => p.status.toLowerCase() !== "completed").length}
              </div>
              <div className="text-[10px] text-amber-500">In Progress</div>
            </div>
          </div>
        </div>

        {/* Tab Navigation */}
        <div className="flex items-center gap-2 mt-6 pt-6 border-t border-slate-800/80 overflow-x-auto">
          <button
            onClick={() => handleTabChange("book")}
            data-testid="tab-book-pickup"
            className={`px-4 py-2 rounded-xl text-xs font-bold transition flex items-center gap-2 whitespace-nowrap ${
              activeTab === "book"
                ? "bg-emerald-600 text-white shadow-lg shadow-emerald-900/50"
                : "bg-slate-800/80 text-slate-300 hover:text-white hover:bg-slate-800"
            }`}
          >
            <Truck className="w-4 h-4" />
            <span>Book Doorstep Pickup</span>
          </button>
          <button
            onClick={() => handleTabChange("pickups")}
            data-testid="tab-my-pickups"
            className={`px-4 py-2 rounded-xl text-xs font-bold transition flex items-center gap-2 whitespace-nowrap ${
              activeTab === "pickups"
                ? "bg-emerald-600 text-white shadow-lg shadow-emerald-900/50"
                : "bg-slate-800/80 text-slate-300 hover:text-white hover:bg-slate-800"
            }`}
          >
            <Clock className="w-4 h-4" />
            <span>My Bookings & Stepper</span>
            <span className="w-5 h-5 rounded-full bg-slate-900 text-emerald-400 text-[10px] flex items-center justify-center font-bold">
              {myPickups.length}
            </span>
          </button>
          <button
            onClick={() => handleTabChange("prices")}
            data-testid="tab-prices"
            className={`px-4 py-2 rounded-xl text-xs font-bold transition flex items-center gap-2 whitespace-nowrap ${
              activeTab === "prices"
                ? "bg-emerald-600 text-white shadow-lg shadow-emerald-900/50"
                : "bg-slate-800/80 text-slate-300 hover:text-white hover:bg-slate-800"
            }`}
          >
            <TrendingUp className="w-4 h-4" />
            <span>Transparent Price Board</span>
          </button>
          <button
            onClick={() => handleTabChange("impact")}
            data-testid="tab-impact"
            className={`px-4 py-2 rounded-xl text-xs font-bold transition flex items-center gap-2 whitespace-nowrap ${
              activeTab === "impact"
                ? "bg-emerald-600 text-white shadow-lg shadow-emerald-900/50"
                : "bg-slate-800/80 text-slate-300 hover:text-white hover:bg-slate-800"
            }`}
          >
            <Award className="w-4 h-4" />
            <span>Green Credits & Impact</span>
          </button>
        </div>
      </div>

      {/* SUCCESS MODAL BANNER */}
      {successBooking && (
        <div className="bg-emerald-950/80 border border-emerald-500/50 rounded-2xl p-6 shadow-xl flex flex-col sm:flex-row items-center justify-between gap-4">
          <div className="flex items-center gap-4">
            <div className="w-12 h-12 rounded-2xl bg-emerald-600 flex items-center justify-center text-white flex-shrink-0">
              <CheckCircle2 className="w-7 h-7" />
            </div>
            <div>
              <div className="text-xs font-bold text-emerald-400 uppercase tracking-wider">
                Pickup Request Booked Successfully!
              </div>
              <div className="text-xl font-extrabold text-white mt-0.5">
                Tracking ID:{" "}
                <span className="font-mono text-emerald-300">{successBooking}</span>
              </div>
              <p className="text-xs text-slate-300 mt-1">
                Your request has been broadcasted to verified local collectors. Status updates sync live below.
              </p>
            </div>
          </div>
          <button
            onClick={() => {
              setSuccessBooking(null);
              handleTabChange("pickups");
            }}
            className="px-4 py-2 bg-emerald-600 hover:bg-emerald-500 text-white text-xs font-bold rounded-xl whitespace-nowrap transition"
          >
            View Live Stepper & Tracking
          </button>
        </div>
      )}

      {/* TAB 1: BOOK DOORSTEP PICKUP */}
      {activeTab === "book" && (
        <div className="grid grid-cols-1 lg:grid-cols-3 gap-6">
          <div className="lg:col-span-2 bg-slate-900 border border-slate-800 rounded-3xl p-6 sm:p-8 shadow-xl space-y-6">
            <div>
              <h2 className="text-xl font-bold text-white flex items-center gap-2">
                <Truck className="w-5 h-5 text-emerald-400" />
                Schedule Doorstep E-Waste Collection
              </h2>
              <p className="text-xs text-slate-400 mt-1">
                Snap 1–4 scrap photos, pick estimated weight, confirm your GPS location, and choose a time window.
              </p>
            </div>

            <form onSubmit={handleBookPickup} className="space-y-6">
              {/* Step 1: Multiple Scrap Photos (1 to 4) */}
              <div>
                <div className="flex items-center justify-between mb-2">
                  <label className="text-xs font-bold text-slate-300">
                    1. Photos of Scrap / Kabad ({photos.length}/{MAX_PHOTOS}){" "}
                    <span className="text-emerald-400 font-normal">(Required)</span>
                  </label>
                  {photos.length > 0 && photos.length < MAX_PHOTOS && (
                    <button
                      type="button"
                      onClick={() => fileInputRef.current?.click()}
                      className="text-xs text-emerald-400 hover:text-emerald-300 flex items-center gap-1 font-semibold"
                    >
                      <Plus className="w-3.5 h-3.5" /> Add Photo
                    </button>
                  )}
                </div>

                <input
                  ref={fileInputRef}
                  type="file"
                  accept="image/*"
                  multiple
                  onChange={handlePhotoSelect}
                  className="hidden"
                />

                {photos.length === 0 ? (
                  <div
                    onClick={() => fileInputRef.current?.click()}
                    className="border-2 border-dashed border-emerald-500/40 hover:border-emerald-400 bg-slate-800/40 hover:bg-slate-800/80 rounded-2xl p-6 text-center cursor-pointer transition flex flex-col items-center justify-center gap-2 group"
                  >
                    <div className="w-12 h-12 rounded-xl bg-emerald-500/10 border border-emerald-500/30 text-emerald-400 flex items-center justify-center group-hover:scale-105 transition">
                      <Camera className="w-6 h-6" />
                    </div>
                    <div>
                      <div className="text-xs font-bold text-white">
                        Tap to Snap or Upload 1–4 Scrap Photos
                      </div>
                      <p className="text-[11px] text-slate-400">
                        Mobile camera or gallery picker. Auto-compressed &lt; 800 KB each.
                      </p>
                    </div>
                    <div className="flex items-center gap-1 text-[11px] font-semibold text-emerald-400 bg-emerald-950/60 border border-emerald-800/80 px-2.5 py-1 rounded-full">
                      <Upload className="w-3 h-3" />
                      <span>Choose Up to 4 Files</span>
                    </div>
                  </div>
                ) : (
                  <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
                    {photos.map((entry, idx) => (
                      <div
                        key={entry.id}
                        className="relative rounded-xl overflow-hidden border border-emerald-500/40 bg-slate-950"
                      >
                        <img
                          src={entry.preview}
                          alt={`Scrap preview ${idx + 1}`}
                          className="w-full h-28 object-cover"
                        />
                        <button
                          type="button"
                          onClick={() => handleRemovePhoto(entry.id)}
                          aria-label={`Remove photo ${idx + 1}`}
                          className="absolute top-1.5 right-1.5 w-6 h-6 rounded-full bg-slate-950/85 hover:bg-rose-600 text-white flex items-center justify-center border border-slate-700 transition"
                        >
                          <X className="w-3.5 h-3.5" />
                        </button>
                        <div className="px-2 py-1 text-[10px] font-mono text-emerald-300 bg-slate-900/90 border-t border-slate-800 flex justify-between">
                          <span>#{idx + 1}</span>
                          <span>{entry.sizeKb} KB</span>
                        </div>
                      </div>
                    ))}
                    {photos.length < MAX_PHOTOS && (
                      <button
                        type="button"
                        onClick={() => fileInputRef.current?.click()}
                        className="h-[136px] rounded-xl border-2 border-dashed border-slate-700 hover:border-emerald-500/60 bg-slate-900/50 hover:bg-slate-900 flex flex-col items-center justify-center gap-1 text-slate-400 hover:text-emerald-300 transition"
                      >
                        <Plus className="w-5 h-5" />
                        <span className="text-[11px] font-semibold">Add More</span>
                      </button>
                    )}
                  </div>
                )}
                {isCompressing && (
                  <p className="text-xs text-emerald-400 mt-2 flex items-center gap-1.5 animate-pulse">
                    <RefreshCw className="w-3 h-3 animate-spin" /> Compressing images...
                  </p>
                )}
              </div>

              {/* Step 2: Estimated Weight Category (TC-BA01) */}
              <div>
                <label className="text-xs font-bold text-slate-300 flex items-center gap-1.5 mb-2">
                  <Scale className="w-3.5 h-3.5 text-emerald-400" />
                  2. Estimated Weight Category{" "}
                  <span className="text-emerald-400 font-normal">(Required)</span>
                </label>
                <div className="grid grid-cols-2 sm:grid-cols-4 gap-2.5">
                  {WEIGHT_CATEGORIES.map((item) => {
                    const selected = weightCategory === item.value;
                    return (
                      <button
                        key={item.value}
                        type="button"
                        onClick={() => setWeightCategory(item.value)}
                        className={`p-3 rounded-xl border text-left transition ${
                          selected
                            ? "bg-emerald-500/20 border-emerald-400 text-white shadow"
                            : "bg-slate-800/70 border-slate-700 text-slate-300 hover:border-slate-500"
                        }`}
                      >
                        <div className="text-xs font-extrabold">{item.label}</div>
                        <div className="text-[10px] text-slate-400 mt-0.5">{item.hint}</div>
                      </button>
                    );
                  })}
                </div>
              </div>

              {/* Step 3: Location Input (TC-BA03) */}
              <div className="space-y-3">
                <div className="flex items-center justify-between">
                  <label className="text-xs font-bold text-slate-300">
                    3. Pickup Address & Doorstep GPS Location
                  </label>
                  <button
                    type="button"
                    onClick={handleGetCurrentLocation}
                    disabled={geoLocating}
                    className="text-xs text-emerald-400 hover:text-emerald-300 font-bold flex items-center gap-1 transition"
                  >
                    <MapPin className="w-3.5 h-3.5" />
                    <span>
                      {geoLocating
                        ? "Detecting Location..."
                        : geoSuccess
                        ? "GPS Locked ✓"
                        : "Detect Current Location"}
                    </span>
                  </button>
                </div>

                {geoWarning && (
                  <div className="text-xs text-amber-300 bg-amber-950/50 border border-amber-500/30 px-3 py-2 rounded-lg">
                    {geoWarning}
                  </div>
                )}

                <div className="relative">
                  <input
                    type="text"
                    required
                    value={address}
                    onChange={(e) => setAddress(e.target.value)}
                    placeholder="Enter your house/flat no., street, area & city"
                    className="w-full bg-slate-800 border border-slate-700 rounded-xl px-4 py-3 text-white text-sm font-semibold focus:outline-none focus:border-emerald-500"
                  />
                  <div className="text-[11px] text-slate-500 mt-1 flex items-center gap-1">
                    <Info className="w-3.5 h-3.5" />
                    <span>
                      {lat !== null && lng !== null
                        ? `Coordinates: ${lat.toFixed(4)}, ${lng.toFixed(4)} (PostGIS Spatial Index active)`
                        : "Waiting for GPS coordinates (address remains editable)"}
                    </span>
                  </div>
                </div>
              </div>

              {/* Step 4: Contact & Slot */}
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                <div>
                  <label className="text-xs font-bold text-slate-300 block mb-1.5">
                    4. Contact Phone Number
                  </label>
                  <input
                    type="tel"
                    required
                    value={phone}
                    onChange={(e) => setPhone(e.target.value)}
                    placeholder="+91 98765 43210"
                    className="w-full bg-slate-800 border border-slate-700 rounded-xl px-4 py-2.5 text-white text-sm font-semibold focus:outline-none focus:border-emerald-500"
                  />
                </div>

                <div>
                  <label className="text-xs font-bold text-slate-300 block mb-1.5">
                    5. Preferred Time Slot
                  </label>
                  <select
                    value={timeSlot}
                    onChange={(e) => setTimeSlot(e.target.value)}
                    className="w-full bg-slate-800 border border-slate-700 rounded-xl px-4 py-2.5 text-white text-sm font-semibold focus:outline-none focus:border-emerald-500"
                  >
                    {TIME_SLOTS.map((s) => (
                      <option key={s} value={s}>
                        {s}
                      </option>
                    ))}
                  </select>
                </div>
              </div>

              {errorMessage && (
                <div className="p-3 bg-red-950/60 border border-red-700 text-red-300 text-xs rounded-xl flex items-center gap-2">
                  <AlertCircle className="w-4 h-4 flex-shrink-0" />
                  <span>{errorMessage}</span>
                </div>
              )}

              <button
                type="submit"
                disabled={loading || isCompressing}
                data-testid="btn-submit-pickup"
                className="w-full bg-emerald-600 hover:bg-emerald-500 disabled:opacity-50 text-white font-extrabold py-3.5 rounded-2xl shadow-lg shadow-emerald-900/40 text-sm transition flex items-center justify-center gap-2"
              >
                <Truck className="w-4 h-4" />
                <span>
                  {loading
                    ? "Uploading Photos & Broadcasting Request..."
                    : "Confirm & Book Doorstep Collection"}
                </span>
              </button>
            </form>
          </div>

          {/* Right Column: Why Formal Recycling + Safety */}
          <div className="space-y-6">
            <div className="bg-slate-900 border border-slate-800 rounded-3xl p-6 shadow-xl space-y-4">
              <h3 className="text-sm font-black text-white uppercase tracking-wider flex items-center gap-2">
                <ShieldCheck className="w-4 h-4 text-emerald-400" />
                Our E-Waste Promise
              </h3>

              <ul className="space-y-3 text-xs text-slate-300">
                <li className="flex items-start gap-2.5">
                  <span className="w-5 h-5 rounded-full bg-emerald-950 text-emerald-400 border border-emerald-700/60 flex items-center justify-center font-bold text-[10px] flex-shrink-0 mt-0.5">
                    ✓
                  </span>
                  <span>
                    <strong>Zero Landfill Leakage:</strong> 100% of material collected is channeled to CPCB-authorized facilities.
                  </span>
                </li>
                <li className="flex items-start gap-2.5">
                  <span className="w-5 h-5 rounded-full bg-emerald-950 text-emerald-400 border border-emerald-700/60 flex items-center justify-center font-bold text-[10px] flex-shrink-0 mt-0.5">
                    ✓
                  </span>
                  <span>
                    <strong>Government Rate Protection:</strong> Eliminates middleman deductions. Fair spot price on electronic scales.
                  </span>
                </li>
                <li className="flex items-start gap-2.5">
                  <span className="w-5 h-5 rounded-full bg-emerald-950 text-emerald-400 border border-emerald-700/60 flex items-center justify-center font-bold text-[10px] flex-shrink-0 mt-0.5">
                    ✓
                  </span>
                  <span>
                    <strong>Instant Cash or Green Credits:</strong> Immediate payout at doorstep upon weight verification.
                  </span>
                </li>
              </ul>
            </div>

            <div className="bg-amber-950/30 border border-amber-800/40 rounded-3xl p-6 shadow-xl space-y-3">
              <h3 className="text-sm font-bold text-amber-300 flex items-center gap-2">
                <AlertCircle className="w-4 h-4 text-amber-400" />
                Disposal Precautions
              </h3>
              <p className="text-xs text-slate-300 leading-relaxed">
                Do not break CRT TV glass or attempt to burn insulation off wires. Store damaged phone batteries in a dry cardboard box away from direct sunlight.
              </p>
            </div>
          </div>
        </div>
      )}

      {/* TAB 2: MY BOOKINGS & STEPPER (TC-BA04 live from backend + Realtime) */}
      {activeTab === "pickups" && (
        <div className="space-y-6">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div>
              <h2 className="text-xl font-bold text-white flex items-center gap-2">
                <Clock className="w-5 h-5 text-emerald-400" />
                My Pickup Requests & Real-Time Tracking
              </h2>
              <p className="text-xs text-slate-400 mt-1">
                Live bookings synced with Supabase Realtime — status updates appear automatically.
              </p>
            </div>
            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={loadPickups}
                disabled={loadingPickups}
                className="px-3 py-2 bg-slate-800 hover:bg-slate-700 text-slate-200 rounded-xl text-xs font-bold transition flex items-center gap-1.5 border border-slate-700"
              >
                <RefreshCw className={`w-3.5 h-3.5 ${loadingPickups ? "animate-spin" : ""}`} />
                <span>Refresh</span>
              </button>
              <button
                onClick={() => handleTabChange("book")}
                className="px-3.5 py-2 bg-emerald-600 hover:bg-emerald-500 text-white rounded-xl text-xs font-bold transition flex items-center gap-1.5 shadow"
              >
                <Truck className="w-3.5 h-3.5" />
                <span>Book Another Pickup</span>
              </button>
            </div>
          </div>

          {loadingPickups && myPickups.length === 0 ? (
            <div className="bg-slate-900 border border-slate-800 rounded-3xl p-8 text-center text-slate-400 text-sm">
              Loading your pickup bookings...
            </div>
          ) : myPickups.length === 0 ? (
            <div className="bg-slate-900 border border-slate-800 rounded-3xl p-8 text-center space-y-3">
              <p className="text-sm text-slate-300 font-semibold">
                No pickup requests found yet for your number.
              </p>
              <p className="text-xs text-slate-400">
                Book your first doorstep pickup with a scrap photo to start live tracking.
              </p>
              <button
                onClick={() => handleTabChange("book")}
                className="px-4 py-2 bg-emerald-600 hover:bg-emerald-500 text-white text-xs font-bold rounded-xl transition inline-flex items-center gap-1.5"
              >
                <Truck className="w-3.5 h-3.5" />
                Book Doorstep Pickup
              </button>
            </div>
          ) : (
            <div className="space-y-4">
              {myPickups.map((req) => {
                const statusLower = (req.status || "").toLowerCase();
                const isCompleted = statusLower === "completed";
                const isArrived = statusLower === "arrived";
                const isDispatched =
                  statusLower === "dispatched" ||
                  statusLower === "accepted" ||
                  isArrived;

                return (
                  <div
                    key={req.id}
                    className="bg-slate-900 border border-slate-800 rounded-3xl p-6 shadow-xl space-y-5"
                  >
                    <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 border-b border-slate-800 pb-4">
                      <div>
                        <div className="flex items-center gap-2 flex-wrap">
                          <span className="font-mono text-base font-black text-emerald-400">
                            {req.public_code}
                          </span>
                          <span
                            className={`text-[10px] font-bold px-2 py-0.5 rounded-full uppercase ${
                              isCompleted
                                ? "bg-emerald-950 text-emerald-300 border border-emerald-700"
                                : "bg-amber-950 text-amber-300 border border-amber-700"
                            }`}
                          >
                            {req.status}
                          </span>
                          {req.weight_category && (
                            <span className="text-[10px] font-bold px-2 py-0.5 rounded-full bg-slate-800 text-slate-300 border border-slate-700">
                              {req.weight_category}
                            </span>
                          )}
                        </div>
                        <div className="text-xs text-slate-400 mt-1">
                          Address: {req.address_text || "GPS Coordinates Logged"}
                          {req.preferred_time_slot
                            ? ` • Slot: ${req.preferred_time_slot}`
                            : ""}
                        </div>
                        {req.notes && req.notes.trim() ? (
                          <div className="text-xs text-slate-300 mt-1.5 flex items-start gap-1.5">
                            <span className="text-slate-500 shrink-0">Items:</span>
                            <span className="italic">{req.notes.trim()}</span>
                          </div>
                        ) : null}
                      </div>

                      <div className="text-left sm:text-right">
                        <div className="text-xs text-slate-400">
                          {new Date(req.created_at).toLocaleString()}
                        </div>
                        <div className="text-xs font-bold text-slate-300">
                          {req.collector_name}
                        </div>
                      </div>
                    </div>

                    {req.photo_urls && req.photo_urls.length > 0 && (
                      <div className="flex items-center gap-2 overflow-x-auto pb-1">
                        {req.photo_urls.map((url, idx) => (
                          <img
                            key={`${req.id}-photo-${idx}`}
                            src={url}
                            alt={`Scrap ${idx + 1}`}
                            className="w-16 h-16 rounded-xl object-cover border border-slate-700 shrink-0"
                          />
                        ))}
                      </div>
                    )}

                    {/* 4-Stage Stepper */}
                    <div className="py-2">
                      <div className="grid grid-cols-4 gap-2 text-center relative">
                        <div className="flex flex-col items-center">
                          <div className="w-8 h-8 rounded-full bg-emerald-600 text-white font-bold text-xs flex items-center justify-center shadow-lg shadow-emerald-900/60 z-10">
                            ✓
                          </div>
                          <div className="text-xs font-bold text-white mt-1.5">
                            1. Requested
                          </div>
                          <div className="text-[10px] text-slate-400">
                            Booking Confirmed
                          </div>
                        </div>

                        <div className="flex flex-col items-center">
                          <div
                            className={`w-8 h-8 rounded-full font-bold text-xs flex items-center justify-center z-10 ${
                              isDispatched || isCompleted
                                ? "bg-emerald-600 text-white shadow-lg shadow-emerald-900/60"
                                : "bg-slate-800 text-slate-400 border border-slate-700"
                            }`}
                          >
                            {isDispatched || isCompleted ? "✓" : "2"}
                          </div>
                          <div
                            className={`text-xs font-bold mt-1.5 ${
                              isDispatched || isCompleted ? "text-white" : "text-slate-500"
                            }`}
                          >
                            2. Accepted
                          </div>
                          <div className="text-[10px] text-slate-400">
                            Collector Matched
                          </div>
                        </div>

                        <div className="flex flex-col items-center">
                          <div
                            className={`w-8 h-8 rounded-full font-bold text-xs flex items-center justify-center z-10 ${
                              isCompleted
                                ? "bg-emerald-600 text-white"
                                : isArrived || isDispatched
                                ? "bg-amber-500 text-slate-950 animate-pulse font-black"
                                : "bg-slate-800 text-slate-400 border border-slate-700"
                            }`}
                          >
                            {isCompleted ? "✓" : "3"}
                          </div>
                          <div
                            className={`text-xs font-bold mt-1.5 ${
                              isDispatched || isCompleted ? "text-white" : "text-slate-500"
                            }`}
                          >
                            3. {isArrived ? "Arrived" : "In Transit"}
                          </div>
                          <div className="text-[10px] text-slate-400">
                            {req.eta || "En Route"}
                          </div>
                        </div>

                        <div className="flex flex-col items-center">
                          <div
                            className={`w-8 h-8 rounded-full font-bold text-xs flex items-center justify-center z-10 ${
                              isCompleted
                                ? "bg-emerald-600 text-white shadow-lg shadow-emerald-900/60"
                                : "bg-slate-800 text-slate-400 border border-slate-700"
                            }`}
                          >
                            {isCompleted ? "✓" : "4"}
                          </div>
                          <div
                            className={`text-xs font-bold mt-1.5 ${
                              isCompleted ? "text-white" : "text-slate-500"
                            }`}
                          >
                            4. Completed
                          </div>
                          <div className="text-[10px] text-slate-400">
                            Cash/Credit Settled
                          </div>
                        </div>
                      </div>
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </div>
      )}

      {/* TAB 3: TRANSPARENT PRICE BOARD (Live from /prices/board + Realtime) */}
      {activeTab === "prices" && (
        <div className="bg-slate-900 border border-slate-800 rounded-3xl p-6 sm:p-8 shadow-xl space-y-6">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div>
              <h2 className="text-xl font-bold text-white flex items-center gap-2">
                <TrendingUp className="w-5 h-5 text-emerald-400" />
                Live E-Waste Benchmark Rate Card
              </h2>
              <p className="text-xs text-slate-400 mt-1">
                Live baseline rates regulated under CPCB EPR guidelines — automatically synced when updated by recyclers or admins.
              </p>
            </div>
            <button
              type="button"
              onClick={loadPriceBoard}
              disabled={loadingPrices}
              className="px-3 py-1.5 bg-slate-800 hover:bg-slate-700 text-slate-200 rounded-lg text-xs font-semibold border border-slate-700 flex items-center gap-1.5"
            >
              <RefreshCw className={`w-3.5 h-3.5 ${loadingPrices ? "animate-spin" : ""}`} />
              <span>Sync Rates</span>
            </button>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
            {priceBoard.map((item) => (
              <div
                key={`${item.district}-${item.category}`}
                className="bg-slate-800/80 border border-slate-700 rounded-2xl p-4 flex items-center gap-4"
              >
                <span className="text-3xl">
                  {CATEGORY_ICONS[item.category] || "♻️"}
                </span>
                <div>
                  <div className="text-sm font-extrabold text-white">
                    {item.category.replace("_", " & ")}
                  </div>
                  <div className="text-sm text-emerald-400 font-black mt-0.5">
                    ₹{item.buyingPrice} / kg
                  </div>
                  <p className="text-[11px] text-slate-400 mt-1">
                    Range: ₹{item.marketMin} – ₹{item.marketMax} • {item.district}
                  </p>
                </div>
              </div>
            ))}
          </div>

          <div className="p-4 bg-slate-800/50 rounded-2xl border border-slate-700/60 text-xs text-slate-300">
            <strong>Price Guarantee:</strong> All registered collectors must honor these live prices on certified electronic scales. No hidden deductions allowed.
          </div>
        </div>
      )}

      {/* TAB 4: GREEN IMPACT & CREDITS */}
      {activeTab === "impact" && (
        <div className="bg-slate-900 border border-slate-800 rounded-3xl p-6 sm:p-8 shadow-xl space-y-6">
          <div>
            <h2 className="text-xl font-bold text-white flex items-center gap-2">
              <Award className="w-5 h-5 text-teal-400" />
              Household Environmental Impact Certificate
            </h2>
            <p className="text-xs text-slate-400 mt-1">
              Your contribution to India&apos;s National Critical Minerals Mission and circular economy.
            </p>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
            <div className="bg-slate-800 border border-slate-700 rounded-2xl p-5 text-center">
              <div className="w-12 h-12 bg-emerald-950 text-emerald-400 rounded-2xl mx-auto flex items-center justify-center font-bold text-xl mb-3">
                <Recycle className="w-6 h-6" />
              </div>
              <div className="text-2xl font-black text-white">18.5 kg</div>
              <div className="text-xs text-slate-400 mt-1">E-Waste Safely Diverted</div>
            </div>

            <div className="bg-slate-800 border border-slate-700 rounded-2xl p-5 text-center">
              <div className="w-12 h-12 bg-teal-950 text-teal-400 rounded-2xl mx-auto flex items-center justify-center font-bold text-xl mb-3">
                <Sparkles className="w-6 h-6" />
              </div>
              <div className="text-2xl font-black text-white">42.8 kg</div>
              <div className="text-xs text-slate-400 mt-1">CO₂ Equivalent Prevented</div>
            </div>

            <div className="bg-slate-800 border border-slate-700 rounded-2xl p-5 text-center">
              <div className="w-12 h-12 bg-amber-950 text-amber-400 rounded-2xl mx-auto flex items-center justify-center font-bold text-xl mb-3">
                <Coins className="w-6 h-6" />
              </div>
              <div className="text-2xl font-black text-white">₹1,840</div>
              <div className="text-xs text-slate-400 mt-1">Fair Cash Earned</div>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
