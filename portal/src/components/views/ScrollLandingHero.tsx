"use client";

import React, { useCallback, useEffect, useRef, useState } from "react";
import * as THREE from "three";
import { useLanguage } from "../../context/LanguageContext";
import { Locale } from "../../lib/i18n";
import { prewarmBackend } from "../../lib/api";
import "./scroll-hero.css";

/* ------------------------------------------------------------------ copy */

type HeroCopy = {
  tagline: string;
  skipLogin: string;
  backToTop: string;
  phase: string;
};

const HERO_COPY: Record<Locale, HeroCopy> = {
  en: {
    tagline: "Har Kabadi Ka Hisaab — Digital, Transparent, Safe",
    skipLogin: "Skip to Login →",
    backToTop: "↑ Back to Top",
    phase: "Phase",
  },
  mr: {
    tagline: "हर कबाडी का हिसाब — डिजिटल, पारदर्शक, सुरक्षित",
    skipLogin: "लॉगिन करा →",
    backToTop: "↑ वर जा",
    phase: "टप्पा",
  },
  hi: {
    tagline: "हर कबाड़ी का हिसाब — डिजिटल, पारदर्शी, सुरक्षित",
    skipLogin: "लॉगिन करें →",
    backToTop: "↑ ऊपर जाएं",
    phase: "चरण",
  },
};

/* ---------------------------------------------------------------- stages */

type Stage = {
  id: string;
  shortTitle: string;
  shortSub: string;
  orbitLabel: string;
  phaseBadge: string;
  title: string;
  desc: string;
  tags: string[];
  color: string;
  iconSvg: string;
};

const STAGES: Stage[] = [
  {
    id: "01",
    shortTitle: "Citizen Request",
    shortSub: "30s Trilingual GPS",
    orbitLabel: "1. CITIZEN",
    phaseBadge: "PHASE 01 / 06 · 1. CITIZEN REQUEST",
    title: "Digitized Pickup Request & 30s Trilingual Booking",
    desc:
      "Households book an e-waste pickup in under 30 seconds in English, Marathi, or Hindi. Snap old laptops, routers, or phones, drop a live GPS pin, and receive an instant REQUEST CONFIRMED digital pass.",
    tags: ["Digitized Pickup Request", "30s Trilingual Booking", "REQUEST CONFIRMED", "Live GPS Pin"],
    color: "#10b981",
    iconSvg:
      '<svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="#34d399" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><rect x="6" y="2" width="12" height="20" rx="3"/><path d="M9 11l2 2 4-4"/></svg>',
  },
  {
    id: "02",
    shortTitle: "Local Collector",
    shortSub: "EV Cart · 24.30 kg",
    orbitLabel: "2. COLLECTOR",
    phaseBadge: "PHASE 02 / 06 · 2. LOCAL COLLECTOR",
    title: "Branded & Secure · Voice & GPS Verified Pickup",
    desc:
      "Verified local Kabadiwala partners arrive in branded electric collection carts equipped with digital weighing scales (24.30 kg live readout), vernacular voice guidance, and GPS-stamped custody transfer.",
    tags: ["Branded & Secure", "Voice & GPS Verified", "Digital Scale 24.30 kg", "Offline-Ready App"],
    color: "#f59e0b",
    iconSvg:
      '<svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="#fbbf24" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="7" width="13" height="9" rx="2"/><path d="M15 10h4l3 3v3h-7z"/><circle cx="6.5" cy="18" r="2"/><circle cx="18.5" cy="18" r="2"/></svg>',
  },
  {
    id: "03",
    shortTitle: "Authorized Recycler",
    shortSub: "Robotic Sorting",
    orbitLabel: "3. RECYCLER",
    phaseBadge: "PHASE 03 / 06 · 3. AUTHORIZED RECYCLER",
    title: "Industrial Processing & Traceable Recycling Chain",
    desc:
      "Collected batches enter CPCB-authorized recycling facilities where automated conveyors, robotic sorting arms, and digital batch logs dismantle motherboards and electronics safely with zero informal dumping.",
    tags: ["Industrial Processing", "Traceable Recycling Chain", "Robotic Dismantling", "Zero Informal Acid Dumping"],
    color: "#06b6d4",
    iconSvg:
      '<svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="#38bdf8" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M3 21h18"/><path d="M5 21V9l5 3V9l5 3V6h4v15"/></svg>',
  },
  {
    id: "04",
    shortTitle: "Metals & E-Waste",
    shortSub: "All Metals · Rare Earths",
    orbitLabel: "4. METALS & E-WASTE",
    phaseBadge: "PHASE 04 / 06 · 4. METALS, RARE EARTHS & E-WASTE RECOVERY",
    title: "All Metals, Rare Earth Elements & E-Waste Material Recovery",
    desc:
      "Verified e-waste moves into authorized recovery where all recoverable fractions—precious and base metals (Cu, Au, Ag, Al, Pd), rare earth elements, circuit boards, wiring harnesses, batteries, display panels, and reusable electronic components—are safely sorted and reclaimed into circular supply chains.",
    tags: [
      "All Metals (Cu · Au · Ag · Al · Pd)",
      "Rare Earth Elements",
      "PCBs, Cables, Batteries & E-Waste",
      "Reusable Secondary Materials",
    ],
    color: "#fbbf24",
    iconSvg:
      '<svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="#fbbf24" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><polygon points="12 2 20 7 20 17 12 22 4 17 4 7 12 2"/><line x1="12" y1="22" x2="12" y2="12"/><polyline points="20 7 12 12 4 7"/></svg>',
  },
  {
    id: "05",
    shortTitle: "CPCB & EPR",
    shortSub: "Form-V & Form-10",
    orbitLabel: "5. CPCB & EPR",
    phaseBadge: "PHASE 05 / 06 · 5. CPCB & EPR COMPLIANCE",
    title: "CPCB CEPR Compliant · Form-V & Form-10 Ready",
    desc:
      "Every verified lot automatically generates immutable Extended Producer Responsibility (EPR) certificates alongside statutory Form-V annual returns and Form-10 manifests for CPCB and SPCB regulatory audits.",
    tags: ["CPCB CEPR Compliant", "Form-V Ready", "Form-10 Manifests", "SHA-256 Audit Trail"],
    color: "#a78bfa",
    iconSvg:
      '<svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="#c4b5fd" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><path d="M9 12l2 2 4-4"/></svg>',
  },
  {
    id: "06",
    shortTitle: "Eco-Friendly Impact",
    shortSub: "55kg CO₂ Saved",
    orbitLabel: "6. ECO IMPACT",
    phaseBadge: "PHASE 06 / 06 · 6. ECO-FRIENDLY IMPACT",
    title: "Eco-Friendly Future · Clean Air, Water & Rewards",
    desc:
      "Preventing toxic heavy-metal leaching keeps soil, air, and groundwater clean while powering a renewable circular economy—rewarding citizens and collectors with real-time 55kg CO₂ impact dashboards and green incentives.",
    tags: ["55kg CO₂ Saved", "Eco-Friendly Future", "Clean Air & Water", "Rewards & Benefits"],
    color: "#34d399",
    iconSvg:
      '<svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="#34d399" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M11 20A7 7 0 0 1 9.8 6.1C15.5 5 17 4.48 19 2c1 2 2 4.18 2 8 0 5.5-4.78 10-10 10Z"/><path d="M2 21c0-3 1.85-5.36 5.08-6C9.5 14.52 12 13 13 12"/></svg>',
  },
];

const FILMSTRIP_STAGES: Stage[] = Array.from({ length: 6 }, (_, i) => STAGES[i % STAGES.length]);

const POPOUT_COLUMNS: { kicker: string; title: string; sub: string; stage: number }[][] = [
  [
    { kicker: "3. AUTHORIZED RECYCLER", title: "Robotic Sorting & Processing", sub: "Industrial Processing · Traceable Chain", stage: 2 },
    { kicker: "2. LOCAL COLLECTOR", title: "Branded EV Cart · 24.30 kg Scale", sub: "Branded & Secure · Voice & GPS Verified", stage: 1 },
    { kicker: "1. CITIZEN REQUEST", title: "30s Trilingual Pickup Booking", sub: "Digitized Pickup Request · 30s Trilingual Booking", stage: 0 },
  ],
  [
    { kicker: "4. METALS, RARE EARTHS & E-WASTE", title: "All Metals, Rare Earths & Electronics", sub: "All Metals · Rare Earths · E-Waste Fractions", stage: 3 },
    { kicker: "5. CPCB & EPR COMPLIANCE", title: "CPCB CEPR · Form-V & Form-10", sub: "CPCB CEPR Compliant · Form-V & Form-10 Ready", stage: 4 },
    { kicker: "6. ECO-FRIENDLY IMPACT", title: "55kg CO₂ Saved · Clean Air & Water", sub: "Eco-Friendly Future · Rewards & Benefits", stage: 5 },
  ],
];

const PHASE_JUMPS = [0.28, 0.41, 0.54, 0.67, 0.8, 0.91];

const BRAND_PHRASE = "KABADIWALA CONNECT";

const KC_EMBLEM_SVG = `<svg width="40" height="40" viewBox="0 0 100 100" fill="none" aria-hidden="true">
<path d="M12 58 A40 40 0 0 1 78 21" stroke="#00e676" stroke-width="8.5" stroke-linecap="round"/>
<polygon points="82,8 89,30 66,24" fill="#00e676"/>
<text x="48" y="61" text-anchor="middle" fill="#ffffff" font-family="Inter, sans-serif" font-weight="900" font-size="37" letter-spacing="-2">KC</text>
<path d="M22 66 H37 L44 73 H64" stroke="#f59e0b" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>
<path d="M25 74 H34 L41 81 H60 L64 77" stroke="#f59e0b" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>
<circle cx="69" cy="73" r="6.5" stroke="#f59e0b" stroke-width="4.5" fill="none"/>
<path d="M76 72 C76 54, 72 44, 92 34 C96 52, 88 64, 76 72 Z" fill="#00e676"/>
<path d="M77 68 C81 56, 85 48, 90 41" stroke="#022c22" stroke-width="2.2" stroke-linecap="round"/>
<path d="M89 65 A40 40 0 0 1 18 76" stroke="#00e676" stroke-width="8.5" stroke-linecap="round"/>
<polygon points="14,85 11,64 31,73" fill="#00e676"/>
</svg>`;

const END_ORBIT_ARC_SPREAD = 2.95;

type EndOrbitItem = { key: string; char: string | null; isLogo: boolean; weight: number; arcOffset: number };

const END_ORBIT_NODES: EndOrbitItem[] = (() => {
  const base: { key: string; char: string | null; isLogo: boolean; weight: number }[] = [
    { key: "logo", char: null, isLogo: true, weight: 2.2 },
  ];
  for (let cIdx = 0; cIdx < BRAND_PHRASE.length; cIdx++) {
    const ch = BRAND_PHRASE.charAt(cIdx);
    base.push({ key: `ch-${cIdx}`, char: ch, isLogo: false, weight: ch === " " ? 0.85 : 0.68 });
  }
  const totalWeight = base.reduce((sum, item) => sum + item.weight, 0);
  let accumulated = 0;
  return base.map((item) => {
    const centerWeight = accumulated + item.weight * 0.5;
    accumulated += item.weight;
    const frac = centerWeight / totalWeight - 0.5;
    return { ...item, arcOffset: frac * END_ORBIT_ARC_SPREAD };
  });
})();

function KcOrbitLogo() {
  return (
    <svg width="78" height="78" viewBox="0 0 100 100" fill="none">
      <path d="M12 58 A40 40 0 0 1 78 21" stroke="#00e676" strokeWidth="8.5" strokeLinecap="round" />
      <polygon points="82,8 89,30 66,24" fill="#00e676" />
      <text
        x="48"
        y="61"
        textAnchor="middle"
        fill="#ffffff"
        fontFamily="Inter, sans-serif"
        fontWeight="900"
        fontSize="37"
        letterSpacing="-2"
      >
        KC
      </text>
      <path d="M22 66 H37 L44 73 H64" stroke="#f59e0b" strokeWidth="5" strokeLinecap="round" strokeLinejoin="round" />
      <path d="M25 74 H34 L41 81 H60 L64 77" stroke="#f59e0b" strokeWidth="5" strokeLinecap="round" strokeLinejoin="round" />
      <circle cx="69" cy="73" r="6.5" stroke="#f59e0b" strokeWidth="4.5" fill="none" />
      <path d="M76 72 C76 54, 72 44, 92 34 C96 52, 88 64, 76 72 Z" fill="#00e676" />
      <path d="M77 68 C81 56, 85 48, 90 41" stroke="#022c22" strokeWidth="2.2" strokeLinecap="round" />
      <path d="M89 65 A40 40 0 0 1 18 76" stroke="#00e676" strokeWidth="8.5" strokeLinecap="round" />
      <polygon points="14,85 11,64 31,73" fill="#00e676" />
    </svg>
  );
}

function StageGlyph({ id }: { id: string }) {
  switch (id) {
    case "01":
      return (
        <svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="#34d399" strokeWidth="2.1" strokeLinecap="round" strokeLinejoin="round">
          <rect x="6" y="2" width="12" height="20" rx="3" />
          <path d="M9 11l2 2 4-4" />
        </svg>
      );
    case "02":
      return (
        <svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="#fbbf24" strokeWidth="2.1" strokeLinecap="round" strokeLinejoin="round">
          <rect x="2" y="7" width="13" height="9" rx="2" />
          <path d="M15 10h4l3 3v3h-7z" />
          <circle cx="6.5" cy="18" r="2" />
          <circle cx="18.5" cy="18" r="2" />
        </svg>
      );
    case "03":
      return (
        <svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="#38bdf8" strokeWidth="2.1" strokeLinecap="round" strokeLinejoin="round">
          <path d="M3 21h18" />
          <path d="M5 21V9l5 3V9l5 3V6h4v15" />
        </svg>
      );
    case "04":
      return (
        <svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="#fbbf24" strokeWidth="2.1" strokeLinecap="round" strokeLinejoin="round">
          <polygon points="12 2 20 7 20 17 12 22 4 17 4 7 12 2" />
          <line x1="12" y1="22" x2="12" y2="12" />
          <polyline points="20 7 12 12 4 7" />
        </svg>
      );
    case "05":
      return (
        <svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="#c4b5fd" strokeWidth="2.1" strokeLinecap="round" strokeLinejoin="round">
          <path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z" />
          <path d="M9 12l2 2 4-4" />
        </svg>
      );
    case "06":
      return (
        <svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="#34d399" strokeWidth="2.1" strokeLinecap="round" strokeLinejoin="round">
          <path d="M11 20A7 7 0 0 1 9.8 6.1C15.5 5 17 4.48 19 2c1 2 2 4.18 2 8 0 5.5-4.78 10-10 10Z" />
          <path d="M2 21c0-3 1.85-5.36 5.08-6C9.5 14.52 12 13 13 12" />
        </svg>
      );
    default:
      return null;
  }
}

const clamp = (v: number, min: number, max: number) => (v < min ? min : v > max ? max : v);
const lerp = (a: number, b: number, t: number) => a + (b - a) * t;

function smoothstep(edge0: number, edge1: number, x: number) {
  const t = clamp((x - edge0) / (edge1 - edge0), 0, 1);
  return t * t * (3 - 2 * t);
}

/* --------------------------------------------------- procedural artwork */

/**
 * Paints a cinematic, layered scene for each stage onto an offscreen canvas and
 * returns it as a data URL. Pure 2D canvas work — no WebGL context involved, so
 * it is safe to call before the renderer exists.
 */
function renderStageScene(stageIndex: number): string {
  const canvas = document.createElement("canvas");
  // 960x420 keeps the artwork crisp on the detail card while cutting the pixel
  // count by ~64% versus the old 1600x700 surface. Each of these is generated
  // during idle time (see the deferred effect in the component) so it never
  // competes with the first Earth frame.
  canvas.width = 960;
  canvas.height = 420;
  const g = canvas.getContext("2d");
  if (!g) return "";
  g.imageSmoothingEnabled = true;
  g.imageSmoothingQuality = "high";
  const W = 1200;
  const H = 525;
  g.scale(canvas.width / W, canvas.height / H);

  const roundRect = (x: number, y: number, w: number, h: number, r: number) => {
    const rad = Math.min(r, w * 0.5, h * 0.5);
    g.beginPath();
    g.moveTo(x + rad, y);
    g.arcTo(x + w, y, x + w, y + h, rad);
    g.arcTo(x + w, y + h, x, y + h, rad);
    g.arcTo(x, y + h, x, y, rad);
    g.arcTo(x, y, x + w, y, rad);
    g.closePath();
  };

  const softShadow = (cx: number, cy: number, rx: number, ry: number, alpha: number) => {
    const sg = g.createRadialGradient(cx, cy, rx * 0.08, cx, cy, rx);
    sg.addColorStop(0, `rgba(4, 12, 14, ${alpha})`);
    sg.addColorStop(0.55, `rgba(4, 12, 14, ${alpha * 0.42})`);
    sg.addColorStop(1, "rgba(4, 12, 14, 0)");
    g.save();
    g.translate(cx, cy);
    g.scale(1, ry / rx);
    g.fillStyle = sg;
    g.beginPath();
    g.arc(0, 0, rx, 0, Math.PI * 2);
    g.fill();
    g.restore();
  };

  const glassPill = (x: number, y: number, w: number, h: number, title: string, sub: string, accent: string) => {
    g.save();
    g.shadowColor = "rgba(2, 12, 10, 0.35)";
    g.shadowBlur = 18;
    g.shadowOffsetY = 6;
    roundRect(x, y, w, h, 16);
    const gp = g.createLinearGradient(x, y, x + w, y + h);
    gp.addColorStop(0, "rgba(10, 28, 24, 0.88)");
    gp.addColorStop(1, "rgba(6, 20, 18, 0.94)");
    g.fillStyle = gp;
    g.fill();
    g.restore();

    roundRect(x, y, w, h, 16);
    g.strokeStyle = accent;
    g.lineWidth = 2;
    g.stroke();

    g.fillStyle = accent;
    g.beginPath();
    g.arc(x + 26, y + h * 0.5, 8, 0, Math.PI * 2);
    g.fill();
    g.strokeStyle = "rgba(255,255,255,0.4)";
    g.lineWidth = 2;
    g.beginPath();
    g.arc(x + 26, y + h * 0.5, 13, 0, Math.PI * 2);
    g.stroke();

    g.fillStyle = "#ffffff";
    g.font = "800 15px 'Inter', sans-serif";
    g.textAlign = "left";
    g.fillText(title, x + 50, y + h * 0.45);

    g.fillStyle = "#6ee7b7";
    g.font = "700 11px 'JetBrains Mono', monospace";
    g.fillText(sub, x + 50, y + h * 0.74);
  };

  const techGrid = (alpha: number) => {
    g.save();
    g.strokeStyle = `rgba(52, 211, 153, ${alpha})`;
    g.lineWidth = 1;
    for (let gx = 0; gx < W; gx += 48) {
      g.beginPath();
      g.moveTo(gx, 0);
      g.lineTo(gx, H);
      g.stroke();
    }
    for (let gy = 0; gy < H; gy += 48) {
      g.beginPath();
      g.moveTo(0, gy);
      g.lineTo(W, gy);
      g.stroke();
    }
    g.restore();
  };

  const hudBrackets = (pad: number, color: string) => {
    g.save();
    g.strokeStyle = color;
    g.lineWidth = 2.5;
    const len = 24;
    g.beginPath();
    g.moveTo(pad, pad + len);
    g.lineTo(pad, pad);
    g.lineTo(pad + len, pad);
    g.stroke();
    g.beginPath();
    g.moveTo(W - pad - len, pad);
    g.lineTo(W - pad, pad);
    g.lineTo(W - pad, pad + len);
    g.stroke();
    g.beginPath();
    g.moveTo(pad, H - pad - len);
    g.lineTo(pad, H - pad);
    g.lineTo(pad + len, H - pad);
    g.stroke();
    g.beginPath();
    g.moveTo(W - pad - len, H - pad);
    g.lineTo(W - pad, H - pad);
    g.lineTo(W - pad, H - pad - len);
    g.stroke();
    g.restore();
  };

  const portrait = (cx: number, cy: number, scale: number) => {
    g.save();
    g.translate(cx, cy);
    g.scale(scale, scale);

    const neckG = g.createLinearGradient(-15, 28, 15, 66);
    neckG.addColorStop(0, "#bd784b");
    neckG.addColorStop(0.55, "#eab083");
    neckG.addColorStop(1, "#a6643a");
    roundRect(-14, 28, 28, 40, 12);
    g.fillStyle = neckG;
    g.fill();

    const backHairG = g.createLinearGradient(-40, -30, 40, 50);
    backHairG.addColorStop(0, "#26150b");
    backHairG.addColorStop(1, "#110804");
    g.fillStyle = backHairG;
    g.beginPath();
    g.ellipse(0, 2, 42, 48, 0, 0, Math.PI * 2);
    g.fill();

    const faceG = g.createRadialGradient(-10, -12, 6, 0, 2, 46);
    faceG.addColorStop(0, "#ffecdc");
    faceG.addColorStop(0.56, "#ebb083");
    faceG.addColorStop(0.9, "#c88253");
    faceG.addColorStop(1, "#9a5930");
    g.fillStyle = faceG;
    g.beginPath();
    g.moveTo(-36, -8);
    g.bezierCurveTo(-36, -37, 36, -37, 36, -8);
    g.bezierCurveTo(36, 21, 21, 43, 0, 45);
    g.bezierCurveTo(-21, 43, -36, 21, -36, -8);
    g.closePath();
    g.fill();

    [-14.5, 14.5].forEach((ex) => {
      g.fillStyle = "#ffffff";
      g.beginPath();
      g.ellipse(ex, 0, 6.4, 4.4, 0, 0, Math.PI * 2);
      g.fill();
      g.fillStyle = "#3b1d0c";
      g.beginPath();
      g.arc(ex, 0, 3.5, 0, Math.PI * 2);
      g.fill();
      g.fillStyle = "#0a0503";
      g.beginPath();
      g.arc(ex, 0, 1.7, 0, Math.PI * 2);
      g.fill();
    });

    g.fillStyle = "#be5b5b";
    g.beginPath();
    g.moveTo(-11.5, 22.5);
    g.quadraticCurveTo(0, 19.5, 11.5, 22.5);
    g.quadraticCurveTo(8.5, 31, 0, 31.5);
    g.quadraticCurveTo(-8.5, 31, -11.5, 22.5);
    g.closePath();
    g.fill();
    g.restore();
  };

  if (stageIndex === 0) {
    const wall = g.createLinearGradient(0, 0, W, H);
    wall.addColorStop(0, "#f8fafc");
    wall.addColorStop(0.55, "#eef6f2");
    wall.addColorStop(1, "#dcebe4");
    g.fillStyle = wall;
    g.fillRect(0, 0, W, H);

    const floor = g.createLinearGradient(0, H * 0.78, 0, H);
    floor.addColorStop(0, "#cfa678");
    floor.addColorStop(1, "#9f7447");
    g.fillStyle = floor;
    g.fillRect(0, H * 0.78, W, H * 0.22);

    roundRect(52, 34, 228, 314, 22);
    const winSky = g.createLinearGradient(52, 34, 52, 348);
    winSky.addColorStop(0, "#bae6fd");
    winSky.addColorStop(0.65, "#f0f9ff");
    winSky.addColorStop(1, "#bbf7d0");
    g.fillStyle = winSky;
    g.fill();
    g.strokeStyle = "#ffffff";
    g.lineWidth = 8;
    g.stroke();

    softShadow(785, 416, 315, 22, 0.28);
    const sofaG = g.createLinearGradient(500, 175, 1080, 395);
    sofaG.addColorStop(0, "#ffffff");
    sofaG.addColorStop(1, "#e2e8f0");
    roundRect(505, 180, 565, 215, 44);
    g.fillStyle = sofaG;
    g.fill();

    const knitG = g.createLinearGradient(790, 215, 905, 365);
    knitG.addColorStop(0, "#10b981");
    knitG.addColorStop(1, "#065f46");
    roundRect(790, 218, 114, 144, 30);
    g.fillStyle = knitG;
    g.fill();

    portrait(847, 166, 1.04);

    g.save();
    g.translate(752, 232);
    g.rotate(-0.18);
    roundRect(-20, -36, 40, 72, 11);
    g.fillStyle = "#0f172a";
    g.fill();
    g.strokeStyle = "#34d399";
    g.lineWidth = 2;
    g.stroke();
    roundRect(-15, -30, 30, 60, 7);
    g.fillStyle = "#10b981";
    g.fill();
    g.restore();

    [44, 72, 100].forEach((rr, idx) => {
      g.strokeStyle = `rgba(16, 185, 129, ${0.48 - idx * 0.13})`;
      g.lineWidth = 2.5;
      g.beginPath();
      g.arc(445, 265, rr, Math.PI * 1.15, Math.PI * 1.85);
      g.stroke();
    });

    softShadow(430, 466, 250, 20, 0.28);
    roundRect(195, 372, 470, 24, 12);
    g.fillStyle = "#c69c6d";
    g.fill();
    g.fillStyle = "#8c6239";
    g.fillRect(235, 396, 16, 96);
    g.fillRect(605, 396, 16, 96);

    roundRect(280, 286, 166, 86, 11);
    const lapG = g.createLinearGradient(280, 286, 446, 372);
    lapG.addColorStop(0, "#f8fafc");
    lapG.addColorStop(1, "#cbd5e1");
    g.fillStyle = lapG;
    g.fill();
    roundRect(289, 295, 148, 68, 7);
    g.fillStyle = "#061412";
    g.fill();
    roundRect(306, 312, 74, 11, 5);
    g.fillStyle = "#34d399";
    g.fill();
    roundRect(306, 331, 106, 9, 4);
    g.fillStyle = "#38bdf8";
    g.fill();

    roundRect(482, 342, 116, 30, 10);
    g.fillStyle = "#ffffff";
    g.fill();

    glassPill(320, 62, 348, 70, "REQUEST CONFIRMED", "30s TRILINGUAL · GPS PINNED", "#10b981");
  } else if (stageIndex === 1) {
    const sky2 = g.createLinearGradient(0, 0, 0, H * 0.72);
    sky2.addColorStop(0, "#7dd3fc");
    sky2.addColorStop(0.55, "#e0f2fe");
    sky2.addColorStop(1, "#ecfdf5");
    g.fillStyle = sky2;
    g.fillRect(0, 0, W, H * 0.72);

    g.fillStyle = "rgba(100, 116, 139, 0.22)";
    roundRect(60, 150, 150, 220, 16);
    g.fill();
    roundRect(235, 115, 175, 255, 16);
    g.fill();
    roundRect(835, 135, 165, 235, 16);
    g.fill();
    roundRect(1025, 170, 130, 200, 16);
    g.fill();

    const road2 = g.createLinearGradient(0, 360, 0, H);
    road2.addColorStop(0, "#334155");
    road2.addColorStop(1, "#0f172a");
    g.fillStyle = road2;
    g.fillRect(0, 360, W, H - 360);

    softShadow(355, 434, 225, 20, 0.36);
    const evBox = g.createLinearGradient(165, 230, 430, 382);
    evBox.addColorStop(0, "#10b981");
    evBox.addColorStop(1, "#065f46");
    roundRect(165, 234, 265, 148, 22);
    g.fillStyle = evBox;
    g.fill();
    g.strokeStyle = "#6ee7b7";
    g.lineWidth = 2.5;
    g.stroke();

    roundRect(186, 268, 222, 54, 12);
    g.fillStyle = "#ffffff";
    g.fill();
    g.fillStyle = "#064e3b";
    g.font = "900 16px 'Inter', sans-serif";
    g.textAlign = "center";
    g.fillText("KABADIWALA CONNECT", 297, 292);

    [238, 376, 502].forEach((wx) => {
      g.fillStyle = "#0f172a";
      g.beginPath();
      g.arc(wx, 392, 34, 0, Math.PI * 2);
      g.fill();
      g.fillStyle = "#f1f5f9";
      g.beginPath();
      g.arc(wx, 392, 18, 0, Math.PI * 2);
      g.fill();
      g.fillStyle = "#10b981";
      g.beginPath();
      g.arc(wx, 392, 7, 0, Math.PI * 2);
      g.fill();
    });

    portrait(686, 178, 0.92);
    roundRect(642, 224, 88, 118, 24);
    g.fillStyle = "#059669";
    g.fill();

    softShadow(938, 444, 108, 13, 0.34);
    roundRect(848, 412, 180, 32, 12);
    g.fillStyle = "#ffffff";
    g.fill();
    roundRect(916, 234, 164, 64, 16);
    g.fillStyle = "#022c22";
    g.fill();
    g.strokeStyle = "#34d399";
    g.lineWidth = 3;
    g.stroke();
    g.fillStyle = "#6ee7b7";
    g.font = "900 24px 'JetBrains Mono', monospace";
    g.textAlign = "center";
    g.fillText("24.30 kg", 998, 270);

    glassPill(60, 52, 340, 70, "DOORSTEP WEIGHING", "OFFLINE SQLITE + 6-CHAR PASS", "#f59e0b");
  } else if (stageIndex === 2) {
    const cleanBg = g.createLinearGradient(0, 0, W, H);
    cleanBg.addColorStop(0, "#0b192c");
    cleanBg.addColorStop(0.55, "#112840");
    cleanBg.addColorStop(1, "#071526");
    g.fillStyle = cleanBg;
    g.fillRect(0, 0, W, H);
    techGrid(0.08);

    softShadow(450, 456, 330, 24, 0.45);
    roundRect(95, 326, 710, 46, 23);
    g.fillStyle = "#1e293b";
    g.fill();
    g.strokeStyle = "#38bdf8";
    g.lineWidth = 2.5;
    g.stroke();

    roundRect(205, 264, 178, 62, 14);
    g.fillStyle = "#059669";
    g.fill();
    g.strokeStyle = "#6ee7b7";
    g.lineWidth = 2;
    g.stroke();

    roundRect(455, 264, 184, 62, 14);
    g.fillStyle = "#0284c7";
    g.fill();
    g.strokeStyle = "#7dd3fc";
    g.lineWidth = 2;
    g.stroke();

    g.strokeStyle = "#f59e0b";
    g.lineWidth = 16;
    g.lineCap = "round";
    g.beginPath();
    g.moveTo(544, 42);
    g.lineTo(598, 136);
    g.lineTo(544, 212);
    g.stroke();

    const scanCone = g.createLinearGradient(544, 212, 544, 275);
    scanCone.addColorStop(0, "rgba(56, 189, 248, 0.58)");
    scanCone.addColorStop(1, "rgba(56, 189, 248, 0)");
    g.fillStyle = scanCone;
    g.beginPath();
    g.moveTo(544, 212);
    g.lineTo(465, 272);
    g.lineTo(622, 272);
    g.closePath();
    g.fill();

    portrait(944, 152, 0.98);
    g.fillStyle = "#facc15";
    g.beginPath();
    g.arc(944, 122, 43, Math.PI, 0);
    g.closePath();
    g.fill();

    roundRect(888, 198, 114, 224, 28);
    g.fillStyle = "#10b981";
    g.fill();
    roundRect(904, 232, 82, 188, 12);
    g.fillStyle = "#f8fafc";
    g.fill();

    glassPill(60, 52, 348, 70, "OPTICAL AI DISMANTLING", "HANDOVER VERIFIED · ZERO TOXINS", "#06b6d4");
  } else if (stageIndex === 3) {
    const studio4 = g.createLinearGradient(0, 0, W, H);
    studio4.addColorStop(0, "#091526");
    studio4.addColorStop(0.5, "#10233f");
    studio4.addColorStop(1, "#050e1c");
    g.fillStyle = studio4;
    g.fillRect(0, 0, W, H);
    techGrid(0.07);

    const aura4 = g.createRadialGradient(W * 0.5, H * 0.54, 40, W * 0.5, H * 0.54, 480);
    aura4.addColorStop(0, "rgba(250, 204, 21, 0.16)");
    aura4.addColorStop(0.5, "rgba(56, 189, 248, 0.12)");
    aura4.addColorStop(1, "rgba(56, 189, 248, 0)");
    g.fillStyle = aura4;
    g.fillRect(0, 0, W, H);

    const ingots = [
      { x: 96, y: 238, sym: "Cu · Al", name: "BASE METALS", sub: "COPPER & ALUMINUM", c1: "#fdba74", c2: "#c2410c", border: "#fb923c" },
      { x: 368, y: 206, sym: "Au · Ag", name: "PRECIOUS METALS", sub: "GOLD · SILVER · PD", c1: "#fef08a", c2: "#ca8a04", border: "#facc15" },
      { x: 642, y: 206, sym: "Nd · Dy", name: "RARE EARTHS", sub: "MAGNETS & PHOSPHORS", c1: "#ddd6fe", c2: "#6d28d9", border: "#a78bfa" },
      { x: 914, y: 238, sym: "PCB · Li", name: "E-WASTE PARTS", sub: "BOARDS · CELLS · IC", c1: "#a7f3d0", c2: "#047857", border: "#34d399" },
    ];

    ingots.forEach((ing) => {
      softShadow(ing.x + 95, ing.y + 178, 96, 16, 0.48);
      roundRect(ing.x, ing.y, 190, 164, 24);
      const cardG = g.createLinearGradient(ing.x, ing.y, ing.x, ing.y + 164);
      cardG.addColorStop(0, "rgba(30, 41, 59, 0.90)");
      cardG.addColorStop(1, "rgba(15, 23, 42, 0.98)");
      g.fillStyle = cardG;
      g.fill();
      g.strokeStyle = ing.border;
      g.lineWidth = 2.8;
      g.stroke();

      const barG = g.createLinearGradient(ing.x + 24, ing.y - 24, ing.x + 166, ing.y + 18);
      barG.addColorStop(0, ing.c1);
      barG.addColorStop(0.5, "#ffffff");
      barG.addColorStop(1, ing.c2);
      g.fillStyle = barG;
      g.beginPath();
      g.moveTo(ing.x + 38, ing.y - 22);
      g.lineTo(ing.x + 152, ing.y - 22);
      g.lineTo(ing.x + 168, ing.y + 16);
      g.lineTo(ing.x + 22, ing.y + 16);
      g.closePath();
      g.fill();

      g.fillStyle = ing.c1;
      g.font = "900 28px 'JetBrains Mono', monospace";
      g.textAlign = "center";
      g.fillText(ing.sym, ing.x + 95, ing.y + 74);

      g.fillStyle = "#ffffff";
      g.font = "800 12px 'Inter', sans-serif";
      g.fillText(ing.name, ing.x + 95, ing.y + 106);

      g.fillStyle = "#94a3b8";
      g.font = "700 10px 'JetBrains Mono', monospace";
      g.fillText(ing.sub, ing.x + 95, ing.y + 128);
    });

    glassPill(395, 44, 410, 70, "METALS · RARE EARTHS · E-WASTE", "COMPLETE MATERIAL & COMPONENT RECOVERY", "#f59e0b");
  } else if (stageIndex === 4) {
    const cGrad = g.createLinearGradient(0, 0, W, H);
    cGrad.addColorStop(0, "#041f18");
    cGrad.addColorStop(0.5, "#063729");
    cGrad.addColorStop(1, "#02140f");
    g.fillStyle = cGrad;
    g.fillRect(0, 0, W, H);
    techGrid(0.08);

    const nPos = [
      { x: 185, y: 255, tag: "FORM-V", sub: "ANNUAL RETURN" },
      { x: 385, y: 315, tag: "RATE CARD", sub: "LIVE BOUNTIES" },
      { x: 815, y: 315, tag: "2-WAY SYNC", sub: "MUTUAL CONFIRM" },
      { x: 1015, y: 255, tag: "FORM-10", sub: "E-MANIFEST" },
    ];

    g.strokeStyle = "rgba(52, 211, 153, 0.55)";
    g.lineWidth = 3.5;
    g.beginPath();
    g.moveTo(185, 255);
    g.lineTo(385, 315);
    g.lineTo(600, 245);
    g.lineTo(815, 315);
    g.lineTo(1015, 255);
    g.stroke();

    nPos.forEach((pt) => {
      roundRect(pt.x - 68, pt.y - 44, 136, 88, 20);
      g.fillStyle = "rgba(6, 38, 30, 0.90)";
      g.fill();
      g.strokeStyle = "#34d399";
      g.lineWidth = 2.5;
      g.stroke();
      g.fillStyle = "#ffffff";
      g.font = "800 15px 'JetBrains Mono', monospace";
      g.textAlign = "center";
      g.fillText(pt.tag, pt.x, pt.y - 2);
      g.fillStyle = "#6ee7b7";
      g.font = "700 10px 'JetBrains Mono', monospace";
      g.fillText(pt.sub, pt.x, pt.y + 18);
    });

    const shGlow = g.createRadialGradient(600, 235, 20, 600, 235, 210);
    shGlow.addColorStop(0, "rgba(52, 211, 153, 0.48)");
    shGlow.addColorStop(1, "rgba(52, 211, 153, 0)");
    g.fillStyle = shGlow;
    g.beginPath();
    g.arc(600, 235, 210, 0, Math.PI * 2);
    g.fill();

    const shGrad = g.createLinearGradient(490, 74, 710, 376);
    shGrad.addColorStop(0, "#6ee7b7");
    shGrad.addColorStop(0.5, "#10b981");
    shGrad.addColorStop(1, "#047857");
    g.fillStyle = shGrad;
    g.beginPath();
    g.moveTo(600, 74);
    g.lineTo(710, 118);
    g.lineTo(710, 216);
    g.quadraticCurveTo(710, 320, 600, 374);
    g.quadraticCurveTo(490, 320, 490, 216);
    g.lineTo(490, 118);
    g.closePath();
    g.fill();
    g.strokeStyle = "#ffffff";
    g.lineWidth = 4;
    g.stroke();

    g.strokeStyle = "#ffffff";
    g.lineWidth = 13;
    g.lineCap = "round";
    g.lineJoin = "round";
    g.beginPath();
    g.moveTo(556, 226);
    g.lineTo(588, 256);
    g.lineTo(650, 190);
    g.stroke();
  } else {
    const sky6 = g.createLinearGradient(0, 0, 0, H * 0.62);
    sky6.addColorStop(0, "#7dd3fc");
    sky6.addColorStop(0.6, "#e0f2fe");
    sky6.addColorStop(1, "#dcfce7");
    g.fillStyle = sky6;
    g.fillRect(0, 0, W, H * 0.62);

    const sun6 = g.createRadialGradient(170, 95, 10, 170, 95, 140);
    sun6.addColorStop(0, "rgba(255, 255, 255, 0.95)");
    sun6.addColorStop(0.4, "rgba(254, 240, 138, 0.45)");
    sun6.addColorStop(1, "rgba(254, 240, 138, 0)");
    g.fillStyle = sun6;
    g.beginPath();
    g.arc(170, 95, 140, 0, Math.PI * 2);
    g.fill();

    const hillFar = g.createLinearGradient(0, 200, 0, 380);
    hillFar.addColorStop(0, "#6ee7b7");
    hillFar.addColorStop(1, "#10b981");
    g.fillStyle = hillFar;
    g.beginPath();
    g.moveTo(0, 275);
    g.quadraticCurveTo(360, 205, 720, 265);
    g.quadraticCurveTo(960, 300, W, 230);
    g.lineTo(W, H);
    g.lineTo(0, H);
    g.closePath();
    g.fill();

    const hillNear = g.createLinearGradient(0, 280, 0, H);
    hillNear.addColorStop(0, "#34d399");
    hillNear.addColorStop(1, "#065f46");
    g.fillStyle = hillNear;
    g.beginPath();
    g.moveTo(0, 325);
    g.quadraticCurveTo(420, 275, 840, 330);
    g.quadraticCurveTo(1040, 355, W, 305);
    g.lineTo(W, H);
    g.lineTo(0, H);
    g.closePath();
    g.fill();

    softShadow(590, 378, 155, 18, 0.3);
    roundRect(435, 180, 310, 178, 26);
    const ecoCard = g.createLinearGradient(435, 180, 435, 358);
    ecoCard.addColorStop(0, "rgba(6, 78, 59, 0.94)");
    ecoCard.addColorStop(1, "rgba(2, 44, 34, 0.98)");
    g.fillStyle = ecoCard;
    g.fill();
    g.strokeStyle = "#6ee7b7";
    g.lineWidth = 3;
    g.stroke();

    g.fillStyle = "#6ee7b7";
    g.font = "900 38px 'JetBrains Mono', monospace";
    g.textAlign = "center";
    g.fillText("-55 kg CO₂", 590, 252);

    g.fillStyle = "#ffffff";
    g.font = "700 13px 'Inter', sans-serif";
    g.fillText("Clean Air · Pure Groundwater · Zero Toxins", 590, 286);

    roundRect(502, 306, 176, 28, 14);
    g.fillStyle = "rgba(52, 211, 153, 0.24)";
    g.fill();
    g.fillStyle = "#a7f3d0";
    g.font = "800 11px 'JetBrains Mono', monospace";
    g.fillText("+450 ECO CREDITS", 590, 324);

    softShadow(885, 464, 58, 13, 0.28);
    portrait(885, 174, 0.92);
    roundRect(840, 220, 90, 118, 24);
    g.fillStyle = "#10b981";
    g.fill();
  }

  const vig = g.createRadialGradient(W * 0.5, H * 0.5, W * 0.36, W * 0.5, H * 0.5, W * 0.7);
  vig.addColorStop(0, "rgba(0,0,0,0)");
  vig.addColorStop(1, "rgba(2, 10, 8, 0.32)");
  g.fillStyle = vig;
  g.fillRect(0, 0, W, H);
  hudBrackets(18, "rgba(52, 211, 153, 0.48)");

  return canvas.toDataURL("image/png");
}

/* --------------------------------------------------------- earth textures */

/**
 * Generates the albedo / bump / specular / night / cloud maps used by the
 * Three.js globe. Pure CPU canvas work; the resulting canvases are uploaded
 * once as `THREE.CanvasTexture` and disposed with the renderer.
 *
 * 512x256 is 16x fewer pixels than the old 2048x1024 set, which is the single
 * biggest win in the hero's startup budget: the whole map build now costs a few
 * milliseconds instead of seconds, so the globe is ready on the first frame.
 */
function buildSatelliteMaps() {
  const texW = 512;
  const texH = 256;

  const make = () => {
    const c = document.createElement("canvas");
    c.width = texW;
    c.height = texH;
    return c;
  };

  const albedoCanvas = make();
  const bumpCanvas = make();
  const specCanvas = make();
  const nightCanvas = make();
  const cloudCanvas = make();

  const actx = albedoCanvas.getContext("2d");
  const bctx = bumpCanvas.getContext("2d");
  const spctx = specCanvas.getContext("2d");
  const nctx = nightCanvas.getContext("2d");
  const cctx = cloudCanvas.getContext("2d");

  if (!actx || !bctx || !spctx || !nctx || !cctx) {
    return { albedoCanvas, bumpCanvas, specCanvas, nightCanvas, cloudCanvas };
  }

  const aImg = actx.createImageData(texW, texH);
  const bImg = bctx.createImageData(texW, texH);
  const sImg = spctx.createImageData(texW, texH);
  const nImg = nctx.createImageData(texW, texH);
  const cImg = cctx.createImageData(texW, texH);

  const aData = aImg.data;
  const bData = bImg.data;
  const sData = sImg.data;
  const nData = nImg.data;
  const cData = cImg.data;

  const nodes = [
    { lon: 78.5, lat: 21.5, rx: 7.5, ry: 11.5, h: 0.98, biome: "forest" },
    { lon: 77.0, lat: 12.0, rx: 4.5, ry: 6.5, h: 0.92, biome: "rainforest" },
    { lon: 85.0, lat: 24.5, rx: 8.5, ry: 6.0, h: 0.94, biome: "forest" },
    { lon: 80.5, lat: 7.5, rx: 1.8, ry: 2.4, h: 0.85, biome: "rainforest" },
    { lon: 86.0, lat: 32.0, rx: 16.5, ry: 6.5, h: 1.42, biome: "alpine" },
    { lon: 55.0, lat: 56.0, rx: 42.0, ry: 16.0, h: 0.9, biome: "forest" },
    { lon: 102.0, lat: 58.0, rx: 46.0, ry: 17.0, h: 0.92, biome: "forest" },
    { lon: 108.0, lat: 34.0, rx: 24.0, ry: 15.0, h: 0.95, biome: "forest" },
    { lon: 101.0, lat: 15.5, rx: 7.0, ry: 9.5, h: 0.88, biome: "rainforest" },
    { lon: 114.0, lat: 0.5, rx: 14.0, ry: 6.5, h: 0.82, biome: "rainforest" },
    { lon: 138.0, lat: 36.5, rx: 4.0, ry: 7.5, h: 0.86, biome: "forest" },
    { lon: 45.0, lat: 24.0, rx: 11.5, ry: 10.5, h: 0.92, biome: "desert" },
    { lon: 62.0, lat: 40.0, rx: 15.0, ry: 9.0, h: 0.88, biome: "desert" },
    { lon: 12.0, lat: 48.0, rx: 15.0, ry: 9.5, h: 0.88, biome: "forest" },
    { lon: -3.5, lat: 40.5, rx: 5.5, ry: 4.5, h: 0.84, biome: "savanna" },
    { lon: 15.0, lat: 62.5, rx: 9.5, ry: 8.5, h: 0.9, biome: "alpine" },
    { lon: -2.0, lat: 54.0, rx: 3.5, ry: 4.5, h: 0.82, biome: "forest" },
    { lon: 13.0, lat: 23.0, rx: 23.0, ry: 11.5, h: 1.02, biome: "desert" },
    { lon: 22.0, lat: 3.0, rx: 16.5, ry: 12.5, h: 0.96, biome: "rainforest" },
    { lon: 36.0, lat: 6.0, rx: 8.5, ry: 9.0, h: 0.94, biome: "savanna" },
    { lon: 24.0, lat: -19.0, rx: 12.5, ry: 14.5, h: 0.92, biome: "savanna" },
    { lon: 46.8, lat: -19.0, rx: 2.8, ry: 6.5, h: 0.86, biome: "rainforest" },
    { lon: -102.0, lat: 46.0, rx: 30.0, ry: 17.5, h: 0.96, biome: "forest" },
    { lon: -113.0, lat: 37.0, rx: 12.0, ry: 15.0, h: 1.24, biome: "alpine" },
    { lon: -148.0, lat: 63.0, rx: 14.0, ry: 6.5, h: 0.92, biome: "alpine" },
    { lon: -96.0, lat: 21.0, rx: 8.5, ry: 8.5, h: 0.86, biome: "forest" },
    { lon: -60.0, lat: -6.5, rx: 16.5, ry: 13.5, h: 1.04, biome: "rainforest" },
    { lon: -71.0, lat: -18.0, rx: 5.0, ry: 21.0, h: 1.36, biome: "alpine" },
    { lon: -56.0, lat: -23.0, rx: 12.5, ry: 15.5, h: 0.92, biome: "savanna" },
    { lon: 134.0, lat: -25.0, rx: 15.5, ry: 11.0, h: 0.94, biome: "desert" },
    { lon: 146.0, lat: -32.0, rx: 6.5, ry: 8.5, h: 0.86, biome: "forest" },
    { lon: 172.0, lat: -42.0, rx: 2.5, ry: 5.5, h: 0.84, biome: "alpine" },
    { lon: -42.0, lat: 72.5, rx: 13.5, ry: 8.5, h: 1.05, biome: "ice" },
    { lon: 0.0, lat: -81.0, rx: 180.0, ry: 13.5, h: 1.12, biome: "ice" },
  ];

  const fbm = (lon: number, lat: number) => {
    let v = 0;
    let amp = 0.52;
    let freq = 0.072;
    for (let o = 0; o < 7; o++) {
      v +=
        amp *
        (Math.sin(lon * freq + o * 2.13) * Math.cos(lat * freq * 1.42 - o * 1.37) +
          Math.sin((lon * 0.88 - lat * 1.12) * freq + o * 0.91) * 0.54);
      freq *= 2.09;
      amp *= 0.48;
    }
    return v;
  };

  const cloudFbm = (lon: number, lat: number) => {
    let v = 0;
    let amp = 0.55;
    let freq = 0.055;
    const swirl = Math.sin(lat * 0.14 + lon * 0.05) * 14.0;
    const slon = lon + swirl;
    for (let o = 0; o < 6; o++) {
      v +=
        amp *
        (Math.sin(slon * freq + o * 1.7) * Math.cos(lat * freq * 1.6 - o * 1.2) +
          Math.cos((slon + lat * 1.4) * freq * 0.9 + o) * 0.5);
      freq *= 2.15;
      amp *= 0.49;
    }
    return v;
  };

  for (let y = 0; y < texH; y++) {
    const lat = 90 - (y / texH) * 180;
    for (let x = 0; x < texW; x++) {
      const lon = (x / texW) * 360 - 180;
      const detail = fbm(lon, lat);
      const fine = fbm(lon * 3.4 + 41.0, lat * 3.4 - 19.0);
      let elev = -0.35 + detail * 0.28 + fine * 0.08;

      let desertW = 0;
      let rainW = 0;
      let alpineW = 0;
      let savannaW = 0;
      let iceW = 0;

      for (let c = 0; c < nodes.length; c++) {
        const ct = nodes[c];
        const dLon = ((lon - ct.lon + 540) % 360) - 180;
        const dLat = lat - ct.lat;
        const d2 = (dLon * dLon) / (ct.rx * ct.rx) + (dLat * dLat) / (ct.ry * ct.ry);
        if (d2 < 2.3) {
          const contrib = ct.h * Math.exp(-d2 * 1.62);
          elev += contrib;
          if (ct.biome === "desert") desertW += contrib;
          else if (ct.biome === "rainforest") rainW += contrib;
          else if (ct.biome === "alpine") alpineW += contrib;
          else if (ct.biome === "savanna") savannaW += contrib;
          else if (ct.biome === "ice") iceW += contrib;
        }
      }

      const idx = (y * texW + x) * 4;

      if (elev < 0.085) {
        const coastProx = Math.max(0, (elev + 0.35) / 0.435);
        const shelf = Math.pow(coastProx, 3.6);
        const shallow = Math.pow(coastProx, 10.5);
        const ridge = Math.max(0, detail) * 10;

        aData[idx] = clamp(4 + shelf * 18 + shallow * 44 + ridge * 0.3, 0, 255);
        aData[idx + 1] = clamp(28 + shelf * 84 + shallow * 82 + ridge * 0.6, 0, 255);
        aData[idx + 2] = clamp(118 + shelf * 92 + shallow * 36 + ridge * 0.9, 0, 255);
        aData[idx + 3] = 255;

        bData[idx] = bData[idx + 1] = bData[idx + 2] = 18;
        bData[idx + 3] = 255;

        sData[idx] = sData[idx + 1] = sData[idx + 2] = 235;
        sData[idx + 3] = 255;

        nData[idx] = nData[idx + 1] = nData[idx + 2] = 0;
        nData[idx + 3] = 255;
      } else {
        const polar = clamp((Math.abs(lat) - 64) / 14 + iceW * 0.72, 0, 1);
        const dFac = clamp(desertW * 1.25 + fine * 0.15, 0, 1);
        const rFac = clamp(rainW * 1.22, 0, 1);
        const sFac = clamp(savannaW * 1.15, 0, 1);
        const snow = clamp((alpineW - 0.56) * 1.85 + (elev - 0.78) * 1.5, 0, 1);
        const relief = clamp((elev - 0.085) * 1.35 + fine * 0.25, 0, 1);

        const r = 34 + dFac * 172 + sFac * 56 - rFac * 16 + polar * 195 + snow * 165 + relief * 26 + fine * 14;
        const g2 = 86 + dFac * 74 + sFac * 34 + rFac * 16 + polar * 148 + snow * 145 + relief * 24 + fine * 12;
        const b = 28 + dFac * 84 + sFac * 14 - rFac * 12 + polar * 212 + snow * 175 + relief * 18 + fine * 10;

        aData[idx] = clamp(r, 0, 255);
        aData[idx + 1] = clamp(g2, 0, 255);
        aData[idx + 2] = clamp(b, 0, 255);
        aData[idx + 3] = 255;

        const bumpVal = clamp(42 + relief * 165 + snow * 48 + fine * 28, 0, 255);
        bData[idx] = bData[idx + 1] = bData[idx + 2] = bumpVal;
        bData[idx + 3] = 255;

        const landSpec = clamp(16 + (polar + snow) * 90, 0, 140);
        sData[idx] = sData[idx + 1] = sData[idx + 2] = landSpec;
        sData[idx + 3] = 255;

        const inhabited = Math.exp(-Math.pow((Math.abs(lat) - 28) / 24, 2));
        const urban =
          Math.pow(Math.max(0, Math.sin(lon * 2.4 + 0.7) * Math.cos(lat * 2.9 - 0.4)), 9) +
          Math.pow(Math.max(0, Math.sin(lon * 4.8 - 1.1) * Math.sin(lat * 5.2 + 0.9)), 12);
        const cityGlow = clamp(urban * inhabited * (1 - polar) * (1 - dFac * 0.75) * 255, 0, 255);
        nData[idx] = cityGlow;
        nData[idx + 1] = Math.round(cityGlow * 0.74);
        nData[idx + 2] = Math.round(cityGlow * 0.26);
        nData[idx + 3] = 255;
      }

      const cNoise = cloudFbm(lon, lat);
      const band =
        Math.exp(-Math.pow((Math.abs(lat) - 6) / 14, 2)) * 0.06 +
        Math.exp(-Math.pow((Math.abs(lat) - 48) / 16, 2)) * 0.08;
      const cAlpha = clamp((cNoise + band - 0.34) * 1.45, 0, 0.42);
      cData[idx] = 226;
      cData[idx + 1] = 242;
      cData[idx + 2] = 255;
      cData[idx + 3] = Math.round(cAlpha * 255);
    }
  }

  actx.putImageData(aImg, 0, 0);
  bctx.putImageData(bImg, 0, 0);
  spctx.putImageData(sImg, 0, 0);
  nctx.putImageData(nImg, 0, 0);
  cctx.putImageData(cImg, 0, 0);

  return { albedoCanvas, bumpCanvas, specCanvas, nightCanvas, cloudCanvas };
}

/* ------------------------------------------------------------- component */

export interface ScrollLandingHeroProps {
  /** Optional override for the smooth-scroll target id. */
  loginTargetId?: string;
}

export function ScrollLandingHero({ loginTargetId = "login-hub" }: ScrollLandingHeroProps) {
  const { locale, setLocale } = useLanguage();
  const copy = HERO_COPY[locale] ?? HERO_COPY.en;

  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const runwayRef = useRef<HTMLElement | null>(null);
  const filmstripRef = useRef<HTMLDivElement | null>(null);
  const filmstripTiltRef = useRef<HTMLDivElement | null>(null);
  const endOrbitRef = useRef<HTMLDivElement | null>(null);
  const endOrbitTiltRef = useRef<HTMLDivElement | null>(null);
  const popoutRef = useRef<HTMLDivElement | null>(null);
  const badgeRef = useRef<HTMLDivElement | null>(null);
  const detailCardRef = useRef<HTMLElement | null>(null);
  const summaryRef = useRef<HTMLElement | null>(null);
  const tabRefs = useRef<(HTMLButtonElement | null)[]>([]);
  const stripCardRefs = useRef<(HTMLDivElement | null)[]>([]);
  const endNodeRefs = useRef<(HTMLDivElement | null)[]>([]);

  const [activeStage, setActiveStage] = useState<number>(-1);
  const [sceneImages, setSceneImages] = useState<string[]>([]);
  const [webglFailed, setWebglFailed] = useState(false);
  const [loginInView, setLoginInView] = useState(false);

  /** Smooth-scrolls to the login hub that sits directly below the runway. */
  const scrollToLogin = useCallback(() => {
    document.getElementById(loginTargetId)?.scrollIntoView({ behavior: "smooth", block: "start" });
  }, [loginTargetId]);

  /** Scrolls the document to a normalised position along the runway. */
  const jumpToProgress = useCallback((target: number) => {
    const runway = runwayRef.current;
    if (!runway) return;
    const rect = runway.getBoundingClientRect();
    const runwayTop = rect.top + window.scrollY;
    const travel = Math.max(1, runway.offsetHeight - window.innerHeight);
    window.scrollTo({ top: runwayTop + clamp(target, 0, 1) * travel, behavior: "smooth" });
  }, []);

  /** Smooth-scrolls back to the very top of the runway, leaving the login hub. */
  const scrollToTop = useCallback(() => {
    const top = document.getElementById("top") ?? document.getElementById("kc-top");
    if (top) top.scrollIntoView({ behavior: "smooth", block: "start" });
    else window.scrollTo({ top: 0, behavior: "smooth" });
  }, []);

  /**
   * Watches the login hub that sits directly below the runway. While it is on
   * screen the navbar CTA becomes "back to top" and the URL is shallow-synced to
   * `/login`; scrolling back above it restores the login CTA and the `/` URL.
   *
   * This effect only flips React state and calls `history.replaceState` — it never
   * creates, moves or removes DOM nodes, so React keeps sole ownership of the tree.
   */
  useEffect(() => {
    prewarmBackend();
  }, []);

  useEffect(() => {
    const target = document.getElementById(loginTargetId);
    if (!target || typeof IntersectionObserver === "undefined") return;

    const observer = new IntersectionObserver(
      (entries) => {
        const entry = entries[entries.length - 1];
        if (!entry) return;
        setLoginInView(entry.isIntersecting);
      },
      // Treat the hub as "in view" once its top edge crosses the lower third of
      // the viewport, so the CTA flips a beat before the cards are centred.
      { threshold: 0, rootMargin: "0px 0px -32% 0px" },
    );

    observer.observe(target);
    return () => observer.disconnect();
  }, [loginTargetId]);

  // Shallow URL sync: `/login` while the hub is on screen, `/` above it.
  useEffect(() => {
    if (typeof window === "undefined") return;
    const nextPath = loginInView ? "/login" : "/";
    if (window.location.pathname === nextPath) return;
    try {
      window.history.replaceState(null, "", nextPath);
    } catch {
      // History can be unavailable in sandboxed/embedded contexts; the page and
      // the scroll experience keep working without it.
    }
  }, [loginInView]);

  /**
   * Paints the six stage illustrations one at a time during idle periods so the
   * first Earth frame is never blocked. The detail card simply renders without a
   * diagram until each image lands, which is imperceptible because the detail
   * card only appears from ~24% of the runway onwards.
   *
   * Uses `requestIdleCallback` when available and falls back to `setTimeout`.
   */
  useEffect(() => {
    type IdleHandle = { kind: "idle" | "timeout"; id: number };
    const handles: IdleHandle[] = [];
    let cancelled = false;
    let next = 0;

    const schedule = (cb: () => void) => {
      if (typeof window === "undefined") return;
      const ric = (window as Window & { requestIdleCallback?: (cb: IdleRequestCallback, opts?: IdleRequestOptions) => number })
        .requestIdleCallback;
      if (typeof ric === "function") {
        const id = ric(() => cb(), { timeout: 1200 });
        handles.push({ kind: "idle", id });
      } else {
        const id = window.setTimeout(cb, 50);
        handles.push({ kind: "timeout", id });
      }
    };

    const paintNext = () => {
      if (cancelled || next >= STAGES.length) return;
      const url = renderStageScene(next);
      if (cancelled) return;
      setSceneImages((prev) => {
        const merged = prev.slice();
        merged[next] = url;
        return merged;
      });
      next += 1;
      if (next < STAGES.length) schedule(paintNext);
    };

    schedule(paintNext);

    return () => {
      cancelled = true;
      if (typeof window === "undefined") return;
      const cic = (window as Window & { cancelIdleCallback?: (id: number) => void }).cancelIdleCallback;
      handles.forEach((handle) => {
        if (handle.kind === "idle" && typeof cic === "function") cic(handle.id);
        else window.clearTimeout(handle.id);
      });
    };
  }, []);

  useEffect(() => {
    const canvas = canvasRef.current;
    const runway = runwayRef.current;
    if (!canvas || !runway) return;

    const prefersReducedMotion =
      typeof window.matchMedia === "function" &&
      window.matchMedia("(prefers-reduced-motion: reduce)").matches;

    const ctx = canvas.getContext("2d");
    if (!ctx) return;

    /* ---- WebGL availability check (fallback handled by the parent page) ---- */
    let renderer: THREE.WebGLRenderer;
    try {
      renderer = new THREE.WebGLRenderer({ alpha: true, antialias: true, powerPreference: "high-performance" });
    } catch {
      // No WebGL context: keep the hero static and let the login section below
      // remain fully usable. Nothing else in the page depends on the renderer.
      setWebglFailed(true);
      return;
    }

    const webglCanvas = renderer.domElement;
    // 512x512 is plenty for the largest on-screen globe (~255px radius at DPR 1)
    // and keeps the first WebGL frame cheap on 2 GB Android-class hardware.
    webglCanvas.width = 512;
    webglCanvas.height = 512;
    renderer.setSize(512, 512, false);
    renderer.setPixelRatio(1);

    const scene = new THREE.Scene();
    const camera = new THREE.PerspectiveCamera(32, 1, 0.1, 100);
    camera.position.set(0, 0, 4.15);

    const maps = buildSatelliteMaps();
    const textures: THREE.CanvasTexture[] = [
      new THREE.CanvasTexture(maps.albedoCanvas),
      new THREE.CanvasTexture(maps.bumpCanvas),
      new THREE.CanvasTexture(maps.specCanvas),
      new THREE.CanvasTexture(maps.nightCanvas),
      new THREE.CanvasTexture(maps.cloudCanvas),
    ];
    const [albedoTex, bumpTex, specTex, nightTex, cloudTex] = textures;
    textures.forEach((t) => {
      t.wrapS = THREE.RepeatWrapping;
      t.wrapT = THREE.ClampToEdgeWrapping;
      t.anisotropy = 4;
    });

    const earthGroup = new THREE.Group();
    earthGroup.rotation.z = 0.23;
    earthGroup.rotation.x = 0.18;
    scene.add(earthGroup);

    const earthGeo = new THREE.SphereGeometry(1, 96, 96);
    const earthMat = new THREE.MeshPhongMaterial({
      map: albedoTex,
      bumpMap: bumpTex,
      bumpScale: 0.028,
      specularMap: specTex,
      specular: new THREE.Color(0x1d4ed8),
      shininess: 18,
      emissiveMap: nightTex,
      emissive: new THREE.Color(0xffb74d),
      emissiveIntensity: 0.45,
    });
    const earthMesh = new THREE.Mesh(earthGeo, earthMat);
    earthGroup.add(earthMesh);

    const cloudGeo = new THREE.SphereGeometry(1.012, 96, 96);
    const cloudMat = new THREE.MeshPhongMaterial({
      map: cloudTex,
      transparent: true,
      opacity: 0.48,
      depthWrite: false,
      shininess: 2,
    });
    const cloudMesh = new THREE.Mesh(cloudGeo, cloudMat);
    earthGroup.add(cloudMesh);

    const atmoGeo = new THREE.SphereGeometry(1.055, 72, 72);
    const atmoMat = new THREE.ShaderMaterial({
      transparent: true,
      blending: THREE.AdditiveBlending,
      side: THREE.BackSide,
      depthWrite: false,
      uniforms: { sunDir: { value: new THREE.Vector3(-0.75, 0.35, 0.56).normalize() } },
      vertexShader: [
        "varying vec3 vNormal;",
        "varying vec3 vWorldNormal;",
        "void main() {",
        "  vNormal = normalize(normalMatrix * normal);",
        "  vWorldNormal = normalize(mat3(modelMatrix) * normal);",
        "  gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);",
        "}",
      ].join("\n"),
      fragmentShader: [
        "uniform vec3 sunDir;",
        "varying vec3 vNormal;",
        "varying vec3 vWorldNormal;",
        "void main() {",
        "  float viewRim = pow(0.68 - dot(vNormal, vec3(0.0, 0.0, 1.0)), 3.2);",
        "  float sunLight = smoothstep(-0.35, 0.65, dot(vWorldNormal, sunDir));",
        "  vec3 dayBlue = vec3(0.24, 0.68, 1.0);",
        "  vec3 twilight = vec3(0.10, 0.35, 0.85);",
        "  vec3 col = mix(twilight, dayBlue, sunLight);",
        "  gl_FragColor = vec4(col, clamp(viewRim * (0.28 + 0.85 * sunLight), 0.0, 0.92));",
        "}",
      ].join("\n"),
    });
    const atmoMesh = new THREE.Mesh(atmoGeo, atmoMat);
    scene.add(atmoMesh);

    const sunLight = new THREE.DirectionalLight(0xfffbeb, 1.38);
    sunLight.position.set(-4.5, 2.1, 3.4);
    scene.add(sunLight);

    const ambientLight = new THREE.AmbientLight(0x0b192c, 0.34);
    scene.add(ambientLight);

    /* ---- React owns every DOM node inside the animated containers; this
       effect only writes transforms / opacity onto refs that JSX rendered. ---- */
    const stripPanels: { el: HTMLDivElement; baseAngle: number }[] = [];
    const endNodes: { el: HTMLDivElement; arcOffset: number; isLogo: boolean }[] = [];

    stripCardRefs.current.forEach((card, pIdx) => {
      if (!card) return;
      stripPanels.push({ el: card, baseAngle: (pIdx / 6) * Math.PI * 2 });
    });

    endNodeRefs.current.forEach((node, nIdx) => {
      const item = END_ORBIT_NODES[nIdx];
      if (!node || !item) return;
      endNodes.push({ el: node, arcOffset: item.arcOffset, isLogo: item.isLogo });
    });

    /* -------------------------------------------------- viewport state ---- */
    const state = {
      w: Math.max(320, window.innerWidth || 1280),
      h: Math.max(320, window.innerHeight || 720),
      dpr: Math.min(window.devicePixelRatio || 1, 2),
      rawScroll: 0,
      smoothScroll: 0,
      earthRot: -0.95,
      stripRot: 0.35,
      velX: 0.0018,
      isDragging: false,
      lastX: 0,
      camX: (window.innerWidth || 1280) * 0.5,
      camY: (window.innerHeight || 720) * 0.49,
      camR: 174,
    };

    const resizeCanvas = () => {
      state.w = Math.max(320, window.innerWidth || 1280);
      state.h = Math.max(320, window.innerHeight || 720);
      state.dpr = Math.min(window.devicePixelRatio || 1, 2);
      canvas.width = state.w * state.dpr;
      canvas.height = state.h * state.dpr;
      ctx.setTransform(state.dpr, 0, 0, state.dpr, 0, 0);
    };
    resizeCanvas();

    const stars: { x: number; y: number; r: number; a: number; twinkle: number }[] = [];
    for (let k = 0; k < 160; k++) {
      stars.push({
        x: Math.random(),
        y: Math.random(),
        r: Math.random() * 1.45 + 0.3,
        a: Math.random() * 0.7 + 0.15,
        twinkle: Math.random() * Math.PI * 2,
      });
    }

    type Meteor = {
      x: number;
      y: number;
      vx: number;
      vy: number;
      len: number;
      size: number;
      life: number;
      maxLife: number;
      delay: number;
      tint: string;
    };

    const spawnMeteor = (initialDelay: number): Meteor => {
      const angle = (18 + Math.random() * 26) * (Math.PI / 180);
      const speed = 190 + Math.random() * 170;
      const tints = ["167, 243, 208", "186, 230, 253", "254, 240, 138", "153, 246, 228"];
      return {
        x: Math.random() * state.w * 1.1 - state.w * 0.15,
        y: -50 - Math.random() * state.h * 0.45,
        vx: Math.cos(angle) * speed,
        vy: Math.sin(angle) * speed,
        len: 105 + Math.random() * 145,
        size: 1.5 + Math.random() * 1.6,
        life: 0,
        maxLife: 1.8 + Math.random() * 1.3,
        delay: initialDelay,
        tint: tints[Math.floor(Math.random() * tints.length)],
      };
    };

    const meteors: Meteor[] = [];
    for (let m = 0; m < 10; m++) {
      meteors.push(spawnMeteor(m * 0.55 + Math.random() * 0.6));
    }

    /* ------------------------------------------------- interaction ------ */
    const onPointerDown = (e: PointerEvent) => {
      state.isDragging = true;
      state.lastX = e.clientX;
    };
    const onPointerMove = (e: PointerEvent) => {
      if (!state.isDragging) return;
      const dx = e.clientX - state.lastX;
      state.lastX = e.clientX;
      state.velX = dx * 0.0045;
      state.earthRot += state.velX;
      state.stripRot += state.velX * 1.25;
    };
    const onPointerUp = () => {
      state.isDragging = false;
    };

    const updateScrollTarget = () => {
      const rect = runway.getBoundingClientRect();
      const total = Math.max(1, runway.offsetHeight - window.innerHeight);
      const travelled = clamp(-rect.top, 0, total);
      state.rawScroll = clamp(travelled / total, 0, 1);
    };

    canvas.addEventListener("pointerdown", onPointerDown);
    window.addEventListener("pointermove", onPointerMove);
    window.addEventListener("pointerup", onPointerUp);
    window.addEventListener("resize", resizeCanvas);
    window.addEventListener("scroll", updateScrollTarget, { passive: true });
    updateScrollTarget();

    /* ------------------------------------------------- render loop ----- */
    let frameId = 0;
    let disposed = false;
    let lastTime = performance.now();
    let lastRenderedStage = -1;

    const renderStageDetail = (idx: number) => {
      if (idx === lastRenderedStage) return;
      lastRenderedStage = idx;
      // Only React state changes here; the badge, diagram, title and tags are
      // declarative JSX keyed off `activeStage`, so React owns every child node.
      setActiveStage(idx);
    };

    const drawGlossyEarth = (cx: number, cy: number, radius: number, rotAngle: number, timeSec: number) => {
      const safeR = Math.max(56, radius);
      earthMesh.rotation.y = rotAngle;
      cloudMesh.rotation.y = rotAngle * 1.16 + timeSec * 0.018;
      renderer.render(scene, camera);

      const halo = ctx.createRadialGradient(cx, cy, safeR * 0.88, cx, cy, safeR * 1.38);
      halo.addColorStop(0, "rgba(56, 189, 248, 0.34)");
      halo.addColorStop(0.45, "rgba(29, 78, 216, 0.14)");
      halo.addColorStop(1, "rgba(2, 12, 9, 0)");
      ctx.fillStyle = halo;
      ctx.beginPath();
      ctx.arc(cx, cy, safeR * 1.38, 0, Math.PI * 2);
      ctx.fill();

      const drawSpan = safeR * 2.16;
      ctx.drawImage(webglCanvas, cx - drawSpan * 0.5, cy - drawSpan * 0.5, drawSpan, drawSpan);
    };

    const renderFrame = (now: number) => {
      if (disposed) return;

      const dt = Math.min(0.05, (now - lastTime) / 1000);
      lastTime = now;
      const timeSec = now * 0.001;

      const scrollAlpha = 1 - Math.exp(-6.2 * dt);
      const camAlpha = 1 - Math.exp(-6.8 * dt);

      state.smoothScroll = lerp(state.smoothScroll, state.rawScroll, scrollAlpha);
      const p = state.smoothScroll;

      if (!state.isDragging) {
        state.earthRot = lerp(state.earthRot, state.earthRot + state.velX * (dt * 60), 1);
        state.stripRot += state.velX * 1.3 * (dt * 60);
      }

      const constantEndSpin = -timeSec * 0.42;
      const inDetailRange = smoothstep(0.2, 0.28, p) * (1 - smoothstep(0.85, 0.92, p));
      const isDesktop = state.w >= 860;

      const targetCx = isDesktop ? lerp(state.w * 0.5, state.w * 0.3, inDetailRange) : state.w * 0.5;
      const targetCy = isDesktop
        ? lerp(state.h * 0.49, state.h * 0.52, inDetailRange)
        : lerp(state.h * 0.48, state.h * 0.3, inDetailRange);

      const baseR = clamp(Math.min(state.w, state.h) * (isDesktop ? 0.305 : 0.265), 124, 255);
      const targetR = lerp(baseR, baseR * 0.96, inDetailRange);

      state.camX = lerp(state.camX, targetCx, camAlpha);
      state.camY = lerp(state.camY, targetCy, camAlpha);
      state.camR = lerp(state.camR, targetR, camAlpha);

      if (endOrbitTiltRef.current) {
        endOrbitTiltRef.current.style.transform = `translateY(${(state.camY - state.h * 0.5).toFixed(1)}px) rotateZ(-12deg) rotateX(12deg)`;
      }

      ctx.clearRect(0, 0, state.w, state.h);

      for (let s = 0; s < stars.length; s++) {
        const st = stars[s];
        const alpha = st.a * (0.6 + 0.4 * Math.sin(timeSec * 1.5 + st.twinkle));
        ctx.fillStyle = `rgba(224, 242, 254, ${alpha.toFixed(3)})`;
        ctx.beginPath();
        ctx.arc(st.x * state.w, st.y * state.h, st.r, 0, Math.PI * 2);
        ctx.fill();
      }

      for (let mi = 0; mi < meteors.length; mi++) {
        const met = meteors[mi];
        if (met.delay > 0) {
          met.delay -= dt;
          continue;
        }
        met.life += dt;
        met.x += met.vx * dt;
        met.y += met.vy * dt;

        const progress = met.life / met.maxLife;
        if (progress >= 1 || met.x > state.w + 180 || met.y > state.h + 180) {
          meteors[mi] = spawnMeteor(0.8 + Math.random() * 1.6);
          continue;
        }

        const fade = Math.sin(progress * Math.PI);
        const speedMag = Math.hypot(met.vx, met.vy) || 1;
        const tailX = met.x - (met.vx / speedMag) * met.len;
        const tailY = met.y - (met.vy / speedMag) * met.len;

        const grad = ctx.createLinearGradient(met.x, met.y, tailX, tailY);
        grad.addColorStop(0, `rgba(255, 255, 255, ${(0.92 * fade).toFixed(3)})`);
        grad.addColorStop(0.22, `rgba(${met.tint}, ${(0.58 * fade).toFixed(3)})`);
        grad.addColorStop(1, `rgba(${met.tint}, 0)`);

        ctx.save();
        ctx.strokeStyle = grad;
        ctx.lineWidth = met.size;
        ctx.lineCap = "round";
        ctx.beginPath();
        ctx.moveTo(met.x, met.y);
        ctx.lineTo(tailX, tailY);
        ctx.stroke();

        ctx.fillStyle = `rgba(255, 255, 255, ${(0.95 * fade).toFixed(3)})`;
        ctx.beginPath();
        ctx.arc(met.x, met.y, met.size * 1.15, 0, Math.PI * 2);
        ctx.fill();
        ctx.restore();
      }

      ctx.save();
      ctx.translate(state.camX, state.camY);
      ctx.rotate(-0.2);
      ctx.strokeStyle = "rgba(52, 211, 153, 0.20)";
      ctx.lineWidth = 1.2;
      ctx.beginPath();
      ctx.ellipse(0, 0, Math.max(80, state.camR * 1.72), Math.max(24, state.camR * 0.44), 0, 0, Math.PI * 2);
      ctx.stroke();
      ctx.restore();

      drawGlossyEarth(state.camX, state.camY, state.camR, state.earthRot, timeSec);

      const heroVis = 1 - smoothstep(0.08, 0.15, p);
      if (filmstripRef.current) {
        filmstripRef.current.style.opacity = heroVis.toFixed(3);
        filmstripRef.current.style.pointerEvents = heroVis > 0.2 ? "auto" : "none";
      }

      const cylRadius = Math.max(175, state.camR * (isDesktop ? 1.66 : 1.52));
      for (let i = 0; i < stripPanels.length; i++) {
        const panel = stripPanels[i];
        const theta = panel.baseAngle + state.stripRot;
        const deg = (theta * 180) / Math.PI;
        const zDepth = Math.cos(theta);
        const frontMask = smoothstep(-0.18, 0.12, zDepth);
        panel.el.style.opacity = (heroVis * frontMask).toFixed(3);
        panel.el.style.visibility = heroVis * frontMask > 0.02 ? "visible" : "hidden";
        panel.el.style.zIndex = zDepth >= 0 ? "6" : "1";
        panel.el.style.transform = `rotateY(${deg.toFixed(2)}deg) translateZ(${cylRadius.toFixed(1)}px)`;
      }

      const popoutVis = smoothstep(0.11, 0.16, p) * (1 - smoothstep(0.21, 0.25, p));
      if (popoutRef.current) {
        popoutRef.current.style.opacity = popoutVis.toFixed(3);
        popoutRef.current.setAttribute("data-visible", popoutVis > 0.25 ? "true" : "false");
      }

      let activeTabIdx = -1;

      if (p >= 0.24 && p < 0.88) {
        const norm = clamp((p - 0.24) / 0.64, 0, 0.999);
        const stageIdx = Math.floor(norm * 6);
        activeTabIdx = stageIdx;
        renderStageDetail(stageIdx);

        const badgeAngle = -0.35 + (stageIdx % 2 === 0 ? 0.55 : -0.45);
        const orbitDist = state.camR * (isDesktop ? 1.25 : 1.15);
        const bx = state.camX + Math.cos(badgeAngle) * orbitDist;
        const by = state.camY + Math.sin(badgeAngle) * orbitDist * 0.65;

        if (badgeRef.current) {
          badgeRef.current.style.left = `${bx.toFixed(1)}px`;
          badgeRef.current.style.top = `${by.toFixed(1)}px`;
          badgeRef.current.setAttribute("data-visible", "true");
        }
        if (detailCardRef.current) detailCardRef.current.setAttribute("data-visible", "true");
      } else {
        if (badgeRef.current) badgeRef.current.setAttribute("data-visible", "false");
        if (detailCardRef.current) detailCardRef.current.setAttribute("data-visible", "false");
        if (lastRenderedStage !== -1) {
          lastRenderedStage = -1;
          setActiveStage(-1);
        }
      }

      const endVis = smoothstep(0.86, 0.92, p);
      if (endOrbitRef.current) endOrbitRef.current.style.opacity = endVis.toFixed(3);
      const endCylRadius = Math.max(195, state.camR * (isDesktop ? 1.32 : 1.24));

      for (let j = 0; j < endNodes.length; j++) {
        const eItem = endNodes[j];
        const eTheta = eItem.arcOffset + constantEndSpin;
        const eDeg = (eTheta * 180) / Math.PI;
        const eZ = Math.cos(eTheta);
        const endFrontMask = smoothstep(-0.16, 0.14, eZ);
        const yLift = eItem.isLogo ? -14 : -10;
        eItem.el.style.opacity = (endVis * endFrontMask).toFixed(3);
        eItem.el.style.visibility = endVis * endFrontMask > 0.02 ? "visible" : "hidden";
        eItem.el.style.zIndex = eZ >= 0 ? "7" : "1";
        eItem.el.style.transform = `translate(-50%, -50%) rotateY(${eDeg.toFixed(2)}deg) translateZ(${endCylRadius.toFixed(1)}px) translateY(${yLift}px)`;
      }

      if (summaryRef.current) {
        summaryRef.current.setAttribute("data-visible", p >= 0.88 ? "true" : "false");
      }

      for (let t = 0; t < PHASE_JUMPS.length; t++) {
        const tab = tabRefs.current[t];
        if (tab) tab.setAttribute("data-active", t === activeTabIdx ? "true" : "false");
      }

      frameId = requestAnimationFrame(renderFrame);
    };

    if (prefersReducedMotion) {
      // Paint a single static frame instead of animating.
      updateScrollTarget();
      state.smoothScroll = state.rawScroll;
      renderFrame(performance.now());
      cancelAnimationFrame(frameId);
      frameId = 0;
    } else {
      frameId = requestAnimationFrame(renderFrame);
    }

    /* ---------------------------------------------------- cleanup ------ */
    return () => {
      disposed = true;
      if (frameId) cancelAnimationFrame(frameId);

      canvas.removeEventListener("pointerdown", onPointerDown);
      window.removeEventListener("pointermove", onPointerMove);
      window.removeEventListener("pointerup", onPointerUp);
      window.removeEventListener("resize", resizeCanvas);
      window.removeEventListener("scroll", updateScrollTarget);

      // Nothing imperative to tear down inside the React-owned containers: the
      // effect only ever wrote inline styles onto nodes React renders.

      // Release GPU resources owned by this instance.
      textures.forEach((t) => t.dispose());
      earthGeo.dispose();
      earthMat.dispose();
      cloudGeo.dispose();
      cloudMat.dispose();
      atmoGeo.dispose();
      atmoMat.dispose();
      renderer.dispose();
    };
  }, []);

  const stageForDetail = activeStage >= 0 ? STAGES[activeStage] : STAGES[0];

  return (
    <div className="kc-landing" id="top">
      {/* Floating glass navbar — the single navbar for the landing page */}
      <header className="kc-navbar kc-glass">
        <div className="kc-nav-left">
          <a href="#kc-top" className="kc-brand">
            <div className="kc-brand-icon" dangerouslySetInnerHTML={{ __html: KC_EMBLEM_SVG }} />
            <div>
              <div className="kc-brand-title">
                <span>KABADIWALA CONNECT</span>
              </div>
              <div className="kc-brand-sub">{copy.tagline}</div>
            </div>
          </a>
        </div>

        <nav className="kc-stage-tabs" aria-label="Stage selector">
          {PHASE_JUMPS.map((jump, idx) => (
            <React.Fragment key={jump}>
              {idx > 0 && <span className="kc-stage-sep">/</span>}
              <button
                type="button"
                className="kc-stage-tab"
                ref={(el) => {
                  tabRefs.current[idx] = el;
                }}
                data-active={activeStage === idx ? "true" : "false"}
                onClick={() => jumpToProgress(jump)}
              >
                {copy.phase} {idx + 1}
              </button>
            </React.Fragment>
          ))}
        </nav>

        <div className="kc-nav-right">
          <button
            type="button"
            className="kc-btn-ghost"
            id="btn-open-login"
            data-mode={loginInView ? "top" : "login"}
            aria-label={loginInView ? copy.backToTop : copy.skipLogin}
            onClick={loginInView ? scrollToTop : scrollToLogin}
          >
            <span key={loginInView ? "top" : "login"} className="kc-cta-label">
              {loginInView ? copy.backToTop : copy.skipLogin}
            </span>
          </button>

          <div className="kc-lang-pill" role="group" aria-label="Language switcher">
            {(["en", "mr", "hi"] as Locale[]).map((l) => (
              <button
                key={l}
                type="button"
                className="kc-lang-btn"
                data-lang={l}
                data-active={locale === l ? "true" : "false"}
                onClick={() => setLocale(l)}
              >
                {l === "mr" ? "मराठी" : l === "hi" ? "हिंदी" : "EN"}
              </button>
            ))}
          </div>
        </div>
      </header>

      {/* 780vh scroll runway */}
      <main id="kc-top" className="kc-scroll-runway" ref={runwayRef}>
        <div className="kc-sticky-stage">
          <canvas className="kc-earth-canvas" ref={canvasRef} aria-hidden="true" />

          <div className="kc-filmstrip-viewport" ref={filmstripRef}>
            <div className="kc-filmstrip-tilt" ref={filmstripTiltRef}>
              {FILMSTRIP_STAGES.map((stage, pIdx) => (
                <div
                  key={`${stage.id}-${pIdx}`}
                  ref={(el) => {
                    stripCardRefs.current[pIdx] = el;
                  }}
                  className="kc-strip-card"
                  role="button"
                  tabIndex={0}
                  data-stage={pIdx}
                  onClick={() => jumpToProgress(0.28 + pIdx * 0.11)}
                  onKeyDown={(ev) => {
                    if (ev.key === "Enter" || ev.key === " ") {
                      ev.preventDefault();
                      jumpToProgress(0.28 + pIdx * 0.11);
                    }
                  }}
                >
                  <div className="kc-strip-card-head">
                    <span className="kc-strip-num kc-mono">{stage.id}</span>
                    <span className="kc-strip-tag kc-mono">P{stage.id}</span>
                  </div>
                  <div className="kc-strip-art" />
                  <div>
                    <div className="kc-strip-title">{stage.shortTitle}</div>
                    <div className="kc-strip-sub">{stage.shortSub}</div>
                  </div>
                </div>
              ))}
            </div>
          </div>

          <div className="kc-end-orbit-viewport" ref={endOrbitRef}>
            <div className="kc-end-orbit-tilt" ref={endOrbitTiltRef}>
              {END_ORBIT_NODES.map((item, nIdx) => (
                <div
                  key={item.key}
                  ref={(el) => {
                    endNodeRefs.current[nIdx] = el;
                  }}
                  className="kc-end-orbit-char"
                >
                  {item.isLogo ? (
                    <KcOrbitLogo />
                  ) : (
                    <span className="kc-end-orbit-text">{item.char === " " ? "\u00a0" : item.char}</span>
                  )}
                </div>
              ))}
            </div>
          </div>

          {webglFailed && (
            <p
              role="status"
              className="kc-glass"
              style={{
                position: "absolute",
                left: "50%",
                top: "50%",
                transform: "translate(-50%, -50%)",
                zIndex: 20,
                padding: "16px 22px",
                fontSize: "0.82rem",
                color: "rgba(214, 240, 231, 0.86)",
                maxWidth: "min(520px, calc(100vw - 32px))",
                textAlign: "center",
              }}
            >
              3D view unavailable on this device. Scroll down to sign in — everything below still works.
            </p>
          )}

          <div className="kc-popout-grid" ref={popoutRef} data-visible="false">
            {POPOUT_COLUMNS.map((col, colIdx) => (
              <div className="kc-popout-col" key={colIdx}>
                {col.map((card) => (
                  <button
                    key={card.kicker}
                    type="button"
                    className="kc-popout-card kc-glass"
                    onClick={() => jumpToProgress(0.28 + card.stage * 0.11)}
                  >
                    <div className="kc-popout-kicker kc-mono">{card.kicker}</div>
                    <h4>{card.title}</h4>
                    <p>{card.sub}</p>
                  </button>
                ))}
              </div>
            ))}
          </div>

          <div className="kc-active-orbit-badge" ref={badgeRef} data-visible="false">
            <div className="kc-orbit-icon-bubble">
              <StageGlyph id={stageForDetail.id} />
            </div>
            <div className="kc-orbit-label-pill kc-mono">{stageForDetail.orbitLabel}</div>
          </div>

          <section className="kc-right-detail-card kc-glass" ref={detailCardRef} data-visible="false" aria-live="polite">
            <div className="kc-detail-diagram">
              {sceneImages[activeStage >= 0 ? activeStage : 0] && (
                // eslint-disable-next-line @next/next/no-img-element
                <img src={sceneImages[activeStage >= 0 ? activeStage : 0]} alt="" />
              )}
            </div>
            <div className="kc-detail-phase-badge kc-mono">{stageForDetail.phaseBadge}</div>
            <h2 className="kc-detail-title">{stageForDetail.title}</h2>
            <p className="kc-detail-desc">{stageForDetail.desc}</p>
            <div className="kc-detail-tags">
              {stageForDetail.tags.map((tag) => (
                <span className="kc-detail-tag" key={tag}>
                  {tag}
                </span>
              ))}
            </div>
          </section>

          <section className="kc-summary-overlay kc-glass" ref={summaryRef} data-visible="false">
            <div className="kc-detail-phase-badge kc-mono">
              DIGITIZING E-WASTE MANAGEMENT · COMPLETE 6-STAGE CIRCULAR LOOP
            </div>
            <h2 className="kc-detail-title" style={{ marginBottom: 0 }}>
              Turning India&apos;s informal scrap network into certified clean impact.
            </h2>
          </section>
        </div>
      </main>
    </div>
  );
}
