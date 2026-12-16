"use client";

import React, { useState, useRef, useEffect } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  MapPin,
  Camera,
  Upload,
  Clock,
  Phone,
  User,
  ArrowRight,
  ArrowLeft,
  ShieldCheck,
  Recycle,
  Sparkles,
  AlertCircle,
  RefreshCw,
  Scale,
  X,
  Plus,
} from "lucide-react";
import { createPickupRequest } from "@/lib/api";
import { compressScrapImage, uploadScrapPhotoToSupabase } from "@/lib/imageUtils";
import { detectCurrentAddress } from "@/lib/geoUtils";
import { useLanguage } from "@/context/LanguageContext";
import { useAuth } from "@/context/AuthContext";

/** localStorage key holding the last phone number used to book a pickup. */
const CITIZEN_PHONE_KEY = "kc_citizen_phone";

interface PhotoEntry {
  id: string;
  file: File;
  preview: string;
  sizeKb: number;
}

const MAX_PHOTOS = 4;

/** Optional "What items are you selling?" copy in all three portal languages. */
const ITEM_NOTE_COPY: Record<
  "en" | "mr" | "hi",
  { label: string; placeholder: string; hint: string }
> = {
  en: {
    label: "What items are you selling? (Optional)",
    placeholder: "e.g., old laptop, broken mixer, charging cables, TV remote",
    hint: "Helps the kabadiwala bring the right tools. Leave blank if unsure.",
  },
  mr: {
    label: "तुम्ही कोणते साहित्य विकत आहात? (ऐच्छिक)",
    placeholder: "उदा. जुना लॅपटॉप, खराब मिक्सर, चार्जिंग केबल्स",
    hint: "कबाडीवाल्याला योग्य साधने आणण्यास मदत होते. माहीत नसल्यास रिकामे सोडा.",
  },
  hi: {
    label: "आप कौन-सा सामान बेच रहे हैं? (वैकल्पिक)",
    placeholder: "उदा. पुराना लैपटॉप, खराब मिक्सर, चार्जिंग केबल",
    hint: "कबाड़ीवाले को सही औज़ार लाने में मदद करता है। पता न हो तो खाली छोड़ें।",
  },
};

const WEIGHT_CATEGORIES = [
  { value: "< 5 kg", label: "< 5 kg", hint: "Small bag / 1–2 gadgets" },
  { value: "5–20 kg", label: "5–20 kg", hint: "Box / TV / small appliance" },
  { value: "20–50 kg", label: "20–50 kg", hint: "Multiple appliances / bulk" },
  { value: "50+ kg", label: "50+ kg", hint: "Commercial / society lot" },
];

const TIME_SLOTS = [
  "Immediate (Next 2 Hours)",
  "Morning (9:00 AM – 12:00 PM)",
  "Afternoon (1:00 PM – 5:00 PM)",
  "Evening (5:00 PM – 8:00 PM)",
];

const DISTRICT_PRESETS = [
  { name: "Mumbai", lat: 19.076, lng: 72.8777 },
  { name: "Pune", lat: 18.5204, lng: 73.8567 },
  { name: "Nagpur", lat: 21.1458, lng: 79.0882 },
  { name: "Thane", lat: 19.2183, lng: 72.9781 },
  { name: "Amravati", lat: 20.932, lng: 77.7523 },
];

export function CitizenPickupBookingView({
  embedded = false,
  onBooked,
  showNavLinks = true,
}: {
  /** Rendered inside an existing shell (no duplicate page chrome). */
  embedded?: boolean;
  /** Called after a successful booking instead of navigating to the tracking page. */
  onBooked?: (publicCode: string, phone: string) => void;
  /** Hide the embedded back/track links when the parent already provides navigation. */
  showNavLinks?: boolean;
}) {
  const router = useRouter();
  const { locale, setLocale, t } = useLanguage();
  const { user } = useAuth();
  const fileInputRef = useRef<HTMLInputElement>(null);

  // 1. Scrap Photos State (1 to 4 photos)
  const [photos, setPhotos] = useState<PhotoEntry[]>([]);
  const [isCompressing, setIsCompressing] = useState<boolean>(false);

  // 2. Estimated Weight Category (TC-BA01)
  const [weightCategory, setWeightCategory] = useState<string>("");

  // 3. Location State (TC-BA03 — no hardcoded Bandra/Amravati defaults)
  const [lat, setLat] = useState<number | null>(null);
  const [lng, setLng] = useState<number | null>(null);
  const [address, setAddress] = useState<string>("Detecting current location...");
  const [geoLocating, setGeoLocating] = useState<boolean>(false);
  const [geoSuccess, setGeoSuccess] = useState<boolean>(false);
  const [geoWarning, setGeoWarning] = useState<string | null>(null);

  // 4. Contact Phone & Time Slot State
  const [customerName, setCustomerName] = useState<string>("");
  const [phone, setPhone] = useState<string>("");
  const [timeSlot, setTimeSlot] = useState<string>("Immediate (Next 2 Hours)");
  const [otp] = useState<string>("123456");

  // 4b. Optional item description ("What items are you selling?")
  const [itemsNote, setItemsNote] = useState<string>("");

  // UI state
  const [loading, setLoading] = useState<boolean>(false);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);

  const handleGetCurrentLocation = async () => {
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
          "Could not access GPS automatically. Please enter your pickup address below or pick a city center."
      );
    } finally {
      setGeoLocating(false);
    }
  };

  useEffect(() => {
    handleGetCurrentLocation();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Pre-fill the contact details so the citizen never retypes what we already
  // know. Order: last phone used on this device, then the signed-in profile.
  useEffect(() => {
    let storedPhone: string | null = null;
    try {
      storedPhone = window.localStorage.getItem(CITIZEN_PHONE_KEY);
    } catch {
      storedPhone = null;
    }
    if (storedPhone) {
      setPhone((prev) => (prev.trim() ? prev : storedPhone as string));
    } else if (user?.phone) {
      setPhone((prev) => (prev.trim() ? prev : user.phone as string));
    }
    if (user?.name) {
      setCustomerName((prev) => (prev.trim() ? prev : user.name as string));
    }
  }, [user?.phone, user?.name]);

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
        `Only ${MAX_PHOTOS} photos are supported per booking. Extra files were skipped.`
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
        err?.message || "Failed to process selected image. Please try another photo."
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

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (photos.length === 0) {
      setErrorMessage("Please upload 1 to 4 photos of your scrap before submitting.");
      return;
    }
    if (!weightCategory) {
      setErrorMessage("Please select an Estimated Weight Category before submitting.");
      return;
    }
    if (!address.trim() || address === "Detecting current location...") {
      setErrorMessage("Please enter your street address / landmark or wait for GPS detection.");
      return;
    }
    if (!customerName.trim()) {
      setErrorMessage("Please enter your full name so the collector knows who to meet.");
      return;
    }

    const formattedPhone = phone.replace(/[^0-9+]/g, "");
    if (formattedPhone.length < 10) {
      setErrorMessage("Please enter a valid 10-digit mobile number for collector coordination.");
      return;
    }

    setLoading(true);
    setErrorMessage(null);

    try {
      // Upload every compressed photo to Supabase Storage; fail loudly if upload fails
      const uploadedUrls = await Promise.all(
        photos.map((entry, index) =>
          uploadScrapPhotoToSupabase(entry.file, `citizen_${index + 1}_${entry.file.name}`)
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
        customer_name: customerName.trim(),
        otp: otp || "123456",
        weight_category: weightCategory,
        preferred_time_slot: timeSlot,
        notes: itemsNote.trim() || undefined,
      });

      if (onBooked) {
        // Remember the number so /citizen/bookings scopes to this citizen.
        try {
          window.localStorage.setItem(CITIZEN_PHONE_KEY, formattedPhone);
        } catch {
          // Storage can be unavailable (private mode); the booking still succeeded.
        }
        setLoading(false);
        onBooked(res.public_code, formattedPhone);
      } else {
        try {
          window.localStorage.setItem(CITIZEN_PHONE_KEY, formattedPhone);
        } catch {
          // Ignore storage failures.
        }
        router.push(`/pickup/track/${res.public_code}`);
      }
    } catch (err: any) {
      setErrorMessage(err?.message || "Something went wrong while booking the pickup.");
      setLoading(false);
    }
  };

  const mainContent = (
    <div className={embedded ? "max-w-3xl mx-auto w-full" : "max-w-3xl mx-auto w-full px-4 py-8 flex-1"}>
      {embedded && showNavLinks && (
        <div className="mb-4 flex items-center justify-between gap-3">
          <Link
            href="/citizen/dashboard"
            className="inline-flex items-center gap-1.5 text-xs font-bold text-teal-400 hover:text-teal-300 transition"
          >
            <ArrowLeft className="w-3.5 h-3.5" />
            Back to Citizen Dashboard
          </Link>
          <Link
            href="/citizen/bookings"
            className="text-xs font-bold text-slate-300 hover:text-white transition"
          >
            My Bookings & Track →
          </Link>
        </div>
      )}
      {/* Banner */}
        <div className="bg-gradient-to-r from-emerald-950/60 via-slate-800/80 to-slate-900 border border-emerald-500/30 rounded-2xl p-6 mb-8 shadow-xl">
          <div className="flex items-start gap-3.5">
            <div className="w-10 h-10 rounded-full bg-emerald-500/20 text-emerald-400 flex items-center justify-center shrink-0 mt-0.5">
              <Sparkles className="w-5 h-5" />
            </div>
            <div>
              <h1 className="text-xl font-bold text-white mb-1">
                Instant Photo-First Scrap Pickup
              </h1>
              <p className="text-sm text-slate-300 leading-relaxed">
                Snap up to 4 photos of your scrap and select an estimated weight range.
                Our verified kabadiwala arrives with digital scales, edge AI classification, and cash in hand.
              </p>
            </div>
          </div>
        </div>

        {errorMessage && (
          <div className="mb-6 p-4 rounded-xl bg-rose-950/50 border border-rose-500/40 text-rose-200 text-sm flex items-center gap-3">
            <AlertCircle className="w-5 h-5 text-rose-400 shrink-0" />
            <span>{errorMessage}</span>
          </div>
        )}

        <form onSubmit={handleSubmit} className="space-y-6">
          {/* STEP 1: Mandatory Scrap Photos (1 to 4) */}
          <div className="bg-slate-800/60 border border-slate-700/70 rounded-2xl p-6 shadow-md">
            <div className="flex items-center justify-between mb-4">
              <div className="flex items-center gap-2.5">
                <div className="w-7 h-7 rounded-lg bg-emerald-500/20 text-emerald-400 font-bold flex items-center justify-center text-xs">
                  1
                </div>
                <div>
                  <h2 className="text-base font-semibold text-white">
                    Photos of Scrap / Kabad ({photos.length}/{MAX_PHOTOS})
                  </h2>
                  <span className="text-[11px] text-emerald-400 font-medium">
                    Upload 1 to 4 clear photos (compressed &lt; 800 KB each)
                  </span>
                </div>
              </div>
              {photos.length > 0 && photos.length < MAX_PHOTOS && (
                <button
                  type="button"
                  onClick={() => fileInputRef.current?.click()}
                  className="flex items-center gap-1.5 text-xs font-semibold text-emerald-300 hover:text-white bg-emerald-500/15 hover:bg-emerald-500/25 px-3 py-1.5 rounded-lg border border-emerald-500/30 transition"
                >
                  <Plus className="w-3.5 h-3.5" />
                  Add Photo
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
                className="border-2 border-dashed border-emerald-500/40 hover:border-emerald-400 bg-slate-900/60 hover:bg-slate-900/90 rounded-2xl p-8 text-center cursor-pointer transition flex flex-col items-center justify-center gap-3 group"
              >
                <div className="w-14 h-14 rounded-2xl bg-emerald-500/10 border border-emerald-500/30 text-emerald-400 flex items-center justify-center group-hover:scale-105 transition">
                  <Camera className="w-7 h-7" />
                </div>
                <div>
                  <div className="text-sm font-bold text-white mb-1">
                    Tap to Snap or Upload 1–4 Scrap Photos
                  </div>
                  <p className="text-xs text-slate-400 max-w-sm">
                    Select multiple photos from your phone or camera. Auto-compressed to &lt; 800 KB before Supabase upload.
                  </p>
                </div>
                <div className="flex items-center gap-2 text-xs font-semibold text-emerald-400 bg-emerald-950/60 border border-emerald-800/80 px-3 py-1.5 rounded-full mt-1">
                  <Upload className="w-3.5 h-3.5" />
                  <span>Choose Up to 4 Photos</span>
                </div>
              </div>
            ) : (
              <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
                {photos.map((entry, idx) => (
                  <div
                    key={entry.id}
                    className="relative rounded-xl overflow-hidden border border-emerald-500/40 bg-slate-950 group"
                  >
                    <img
                      src={entry.preview}
                      alt={`Scrap preview ${idx + 1}`}
                      className="w-full h-32 object-cover"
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
                    className="h-[156px] rounded-xl border-2 border-dashed border-slate-700 hover:border-emerald-500/60 bg-slate-900/50 hover:bg-slate-900 flex flex-col items-center justify-center gap-1.5 text-slate-400 hover:text-emerald-300 transition"
                  >
                    <Plus className="w-6 h-6" />
                    <span className="text-xs font-semibold">Add More</span>
                  </button>
                )}
              </div>
            )}
            {isCompressing && (
              <p className="text-xs text-emerald-400 mt-2 flex items-center gap-1.5 animate-pulse">
                <RefreshCw className="w-3 h-3 animate-spin" /> Compressing selected images...
              </p>
            )}
          </div>

          {/* Optional: What items are you selling? */}
          <div className="bg-slate-800/60 border border-slate-700/70 rounded-2xl p-6 shadow-md">
            <label
              htmlFor="items-note"
              className="block text-base font-semibold text-white mb-1"
            >
              {ITEM_NOTE_COPY[locale].label}
            </label>
            <p className="text-[11px] text-slate-400 mb-3">
              {ITEM_NOTE_COPY[locale].hint}
            </p>
            <textarea
              id="items-note"
              value={itemsNote}
              onChange={(e) => setItemsNote(e.target.value)}
              maxLength={500}
              rows={2}
              placeholder={ITEM_NOTE_COPY[locale].placeholder}
              className="w-full resize-none rounded-xl bg-slate-900/70 border border-slate-700 focus:border-emerald-400 focus:ring-2 focus:ring-emerald-500/20 outline-none px-4 py-3 text-sm text-white placeholder:text-slate-500 transition"
            />
          </div>

          {/* STEP 2: Estimated Weight Category (TC-BA01) */}
          <div className="bg-slate-800/60 border border-slate-700/70 rounded-2xl p-6 shadow-md">
            <div className="flex items-center gap-2.5 mb-4">
              <div className="w-7 h-7 rounded-lg bg-emerald-500/20 text-emerald-400 font-bold flex items-center justify-center text-xs">
                2
              </div>
              <div>
                <h2 className="text-base font-semibold text-white flex items-center gap-2">
                  Estimated Weight Category
                  <Scale className="w-4 h-4 text-emerald-400" />
                </h2>
                <span className="text-[11px] text-emerald-400 font-medium">
                  Required — helps assign the right vehicle capacity
                </span>
              </div>
            </div>

            <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
              {WEIGHT_CATEGORIES.map((item) => {
                const selected = weightCategory === item.value;
                return (
                  <button
                    key={item.value}
                    type="button"
                    onClick={() => setWeightCategory(item.value)}
                    className={`p-3 rounded-xl border text-left transition ${
                      selected
                        ? "bg-emerald-500/20 border-emerald-400 text-white shadow-md shadow-emerald-500/10"
                        : "bg-slate-900/70 border-slate-700 text-slate-300 hover:border-slate-500"
                    }`}
                  >
                    <div className="text-sm font-bold">{item.label}</div>
                    <div className="text-[11px] text-slate-400 mt-0.5">{item.hint}</div>
                  </button>
                );
              })}
            </div>
          </div>

          {/* STEP 3: Pickup Address & Doorstep GPS Location (TC-BA03) */}
          <div className="bg-slate-800/60 border border-slate-700/70 rounded-2xl p-6 shadow-md">
            <div className="flex items-center justify-between mb-4">
              <div className="flex items-center gap-2.5">
                <div className="w-7 h-7 rounded-lg bg-emerald-500/20 text-emerald-400 font-bold flex items-center justify-center text-xs">
                  3
                </div>
                <h2 className="text-base font-semibold text-white">
                  Pickup Address & GPS Location
                </h2>
              </div>
              <button
                type="button"
                onClick={handleGetCurrentLocation}
                disabled={geoLocating}
                className="flex items-center gap-1.5 text-xs font-semibold text-emerald-400 bg-emerald-500/10 hover:bg-emerald-500/20 border border-emerald-500/30 px-3 py-1.5 rounded-lg transition"
              >
                <MapPin className="w-3.5 h-3.5" />
                {geoLocating
                  ? "Locating..."
                  : geoSuccess
                  ? "GPS Locked ✓"
                  : "Detect Current Location"}
              </button>
            </div>

            <div className="space-y-3">
              {geoWarning && (
                <div className="text-xs text-amber-300 bg-amber-950/50 border border-amber-500/30 px-3 py-2 rounded-lg">
                  {geoWarning}
                </div>
              )}

              <div>
                <label className="block text-xs font-medium text-slate-400 mb-1">
                  Street Address / Landmark (Editable)
                </label>
                <input
                  type="text"
                  value={address}
                  onChange={(e) => setAddress(e.target.value)}
                  placeholder="Enter house/flat no., street, area & city"
                  className="w-full px-3.5 py-2.5 rounded-xl bg-slate-900 border border-slate-700 text-white placeholder-slate-500 text-sm focus:outline-none focus:border-emerald-500"
                  required
                />
              </div>

              <div className="flex flex-wrap gap-1.5 pt-1">
                <span className="text-[11px] text-slate-400 self-center mr-1">
                  City Center Coordinates (if GPS unavailable):
                </span>
                {DISTRICT_PRESETS.map((p) => (
                  <button
                    key={p.name}
                    type="button"
                    onClick={() => {
                      setLat(p.lat);
                      setLng(p.lng);
                      if (!address.trim() || address === "Detecting current location...") {
                        setAddress(`${p.name}, Maharashtra`);
                      }
                      setGeoSuccess(true);
                      setGeoWarning(null);
                    }}
                    className={`text-xs px-2.5 py-1 rounded-md border transition ${
                      lat === p.lat && lng === p.lng
                        ? "bg-emerald-500/20 border-emerald-500/60 text-emerald-300 font-medium"
                        : "bg-slate-900/60 border-slate-700 text-slate-400 hover:text-slate-200"
                    }`}
                  >
                    {p.name}
                  </button>
                ))}
              </div>

              <div className="text-[11px] text-slate-400 font-mono bg-slate-950/60 p-2.5 rounded-lg border border-slate-800 flex items-center justify-between">
                <span>
                  {lat !== null && lng !== null
                    ? `Lat: ${lat} | Lng: ${lng}`
                    : "Waiting for GPS or city selection"}
                </span>
                <span className="text-emerald-400">
                  {lat !== null && lng !== null ? "PostGIS Coordinates Ready" : "Pending GPS"}
                </span>
              </div>
            </div>
          </div>

          {/* STEP 4: Contact Phone & Preferred Time Window */}
          <div className="bg-slate-800/60 border border-slate-700/70 rounded-2xl p-6 shadow-md">
            <div className="flex items-center gap-2.5 mb-4">
              <div className="w-7 h-7 rounded-lg bg-emerald-500/20 text-emerald-400 font-bold flex items-center justify-center text-xs">
                4
              </div>
              <h2 className="text-base font-semibold text-white">
                Contact & Preferred Slot
              </h2>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <div>
                <label className="block text-xs font-medium text-slate-400 mb-1">
                  {t.fullName}
                </label>
                <div className="relative">
                  <User className="w-4 h-4 text-slate-500 absolute left-3 top-3" />
                  <input
                    type="text"
                    value={customerName}
                    onChange={(e) => setCustomerName(e.target.value)}
                    placeholder={t.fullNamePlaceholder}
                    maxLength={120}
                    autoComplete="name"
                    className="w-full pl-9 pr-3.5 py-2.5 rounded-xl bg-slate-900 border border-slate-700 text-white placeholder-slate-500 text-sm focus:outline-none focus:border-emerald-500"
                    required
                  />
                </div>
              </div>

              <div>
                <label className="block text-xs font-medium text-slate-400 mb-1">
                  Mobile Number (For Collector Arrival Call)
                </label>
                <div className="relative">
                  <Phone className="w-4 h-4 text-slate-500 absolute left-3 top-3" />
                  <input
                    type="tel"
                    value={phone}
                    onChange={(e) => setPhone(e.target.value)}
                    placeholder="+91 98765 43210"
                    className="w-full pl-9 pr-3.5 py-2.5 rounded-xl bg-slate-900 border border-slate-700 text-white placeholder-slate-500 text-sm focus:outline-none focus:border-emerald-500"
                    required
                  />
                </div>
                <span className="text-[10px] text-slate-500 mt-1 block">
                  One-time OTP verification (Demo: 123456)
                </span>
              </div>

              <div>
                <label className="block text-xs font-medium text-slate-400 mb-1">
                  Preferred Pickup Window
                </label>
                <div className="relative">
                  <Clock className="w-4 h-4 text-slate-500 absolute left-3 top-3" />
                  <select
                    value={timeSlot}
                    onChange={(e) => setTimeSlot(e.target.value)}
                    className="w-full pl-9 pr-3.5 py-2.5 rounded-xl bg-slate-900 border border-slate-700 text-white text-sm focus:outline-none focus:border-emerald-500 appearance-none"
                  >
                    {TIME_SLOTS.map((slot) => (
                      <option key={slot} value={slot} className="bg-slate-900 text-white">
                        {slot}
                      </option>
                    ))}
                  </select>
                </div>
              </div>
            </div>
          </div>

          {/* Submit Action */}
          <button
            type="submit"
            disabled={loading || isCompressing}
            data-testid="btn-submit-pickup"
            className="w-full py-4 rounded-xl font-bold text-slate-950 bg-gradient-to-r from-emerald-400 to-teal-400 hover:from-emerald-300 hover:to-teal-300 shadow-lg shadow-emerald-500/20 flex items-center justify-center gap-2 transition disabled:opacity-50 text-base"
          >
            {loading ? (
              <span>Uploading Photos & Dispatching Request...</span>
            ) : (
              <>
                <span>Confirm & Book Doorstep Collection</span>
                <ArrowRight className="w-5 h-5" />
              </>
            )}
          </button>
        </form>
      </div>
  );

  if (embedded) {
    return mainContent;
  }

  return (
    <div className="min-h-screen bg-slate-900 text-slate-100 flex flex-col justify-between">
      {/* Top Bar */}
      <header className="border-b border-slate-800 bg-slate-900/90 backdrop-blur sticky top-0 z-40 px-4 py-3.5">
        <div className="max-w-4xl mx-auto flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-2.5">
            <div className="w-10 h-10 rounded-xl bg-emerald-500/10 border border-emerald-500/20 flex items-center justify-center text-emerald-400 font-bold">
              <Recycle className="w-5 h-5 text-emerald-400" />
            </div>
            <div>
              <div className="flex items-center gap-2">
                <span className="font-bold tracking-tight text-white text-base">
                  Kabadiwala Connect
                </span>
                <span className="text-[10px] font-bold uppercase tracking-wider bg-emerald-500/20 text-emerald-300 px-2 py-0.5 rounded-full border border-emerald-500/30">
                  Citizen Portal
                </span>
              </div>
              <p className="text-xs text-slate-400">
                Photo-First Doorstep Scrap Collection
              </p>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2.5">
            <Link
              href="/citizen/dashboard"
              className="px-2.5 py-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 border border-slate-700 text-xs font-bold text-teal-300 inline-flex items-center gap-1 transition"
            >
              <ArrowLeft className="w-3.5 h-3.5" />
              Citizen Dashboard
            </Link>
            <Link
              href="/citizen/bookings"
              className="px-2.5 py-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 border border-slate-700 text-xs font-bold text-slate-200 transition"
            >
              Track My Pickups
            </Link>
            <div className="flex items-center bg-slate-800 border border-slate-700 rounded-lg p-0.5 text-xs">
              {(["mr", "hi", "en"] as const).map((code) => (
                <button
                  key={code}
                  type="button"
                  onClick={() => setLocale(code)}
                  className={`px-2 py-1 rounded-md font-semibold transition ${
                    locale === code
                      ? "bg-emerald-500 text-slate-950"
                      : "text-slate-300 hover:text-white"
                  }`}
                >
                  {code === "mr" ? "मराठी" : code === "hi" ? "हिंदी" : "EN"}
                </button>
              ))}
            </div>
            <div className="text-right hidden md:block">
              <span className="text-xs text-emerald-400 font-medium flex items-center gap-1.5">
                <ShieldCheck className="w-4 h-4" /> 100% Cash at Doorstep
              </span>
              <p className="text-[11px] text-slate-400">Verified EPR Recyclers</p>
            </div>
          </div>
        </div>
      </header>

      <main className="flex-1">{mainContent}</main>

      {/* Footer */}
      <footer className="border-t border-slate-800 py-4 px-4 text-center text-xs text-slate-500">
        Kabadiwala Connect — Photo-First Doorstep E-Waste Collection
      </footer>
    </div>
  );
}
