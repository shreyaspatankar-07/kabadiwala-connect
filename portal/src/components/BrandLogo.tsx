"use client";

import React from "react";
import kcIcon from "@/app/icon.png";

export interface BrandLogoProps {
  /** Rendered square size in px (width = height). */
  size?: number;
  className?: string;
  /** Optional decorative mode for use next to an already-labelled brand. */
  decorative?: boolean;
}

/**
 * Single source of truth for the Kabadiwala Connect brand mark.
 *
 * Renders `portal/src/app/icon.png` directly (the same asset Next.js uses for
 * the favicon / apple-icon) so the landing page and every inner portal route
 * show an identical logo. No solid background box is drawn behind the image.
 */
export function BrandLogo({ size = 40, className = "", decorative = false }: BrandLogoProps) {
  return (
    <img
      src={kcIcon.src}
      alt={decorative ? "" : "Kabadiwala Connect"}
      aria-hidden={decorative ? "true" : undefined}
      width={size}
      height={size}
      draggable={false}
      className={`object-contain shrink-0 ${className}`.trim()}
      style={{ width: size, height: size }}
    />
  );
}

export default BrandLogo;
