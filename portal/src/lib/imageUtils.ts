import { supabase } from "./supabaseClient";

/**
 * Compress an image file client-side using HTML5 Canvas to WebP/JPEG under maxKB.
 */
export async function compressImageToWebP(
  file: File,
  maxKB = 800,
  initialQuality = 0.85
): Promise<Blob> {
  if (typeof window === "undefined") {
    return file;
  }

  const imageBitmap = await new Promise<HTMLImageElement>((resolve, reject) => {
    const img = new Image();
    const url = URL.createObjectURL(file);
    img.onload = () => {
      URL.revokeObjectURL(url);
      resolve(img);
    };
    img.onerror = () => {
      URL.revokeObjectURL(url);
      reject(new Error("Could not decode the selected image file."));
    };
    img.src = url;
  });

  const maxDimension = 1600;
  let { width, height } = imageBitmap;
  if (width > maxDimension || height > maxDimension) {
    const scale = Math.min(maxDimension / width, maxDimension / height);
    width = Math.max(1, Math.round(width * scale));
    height = Math.max(1, Math.round(height * scale));
  }

  const canvas = document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  const ctx = canvas.getContext("2d");
  if (!ctx) {
    throw new Error("Canvas 2D context is unavailable for image compression.");
  }
  ctx.drawImage(imageBitmap, 0, 0, width, height);

  const maxBytes = maxKB * 1024;
  const encode = (mime: string, quality: number): Promise<Blob> =>
    new Promise((resolve, reject) => {
      canvas.toBlob(
        (blob) => {
          if (blob) resolve(blob);
          else reject(new Error(`Failed to encode image as ${mime}.`));
        },
        mime,
        quality
      );
    });

  let quality = initialQuality;
  let mime = "image/webp";
  let result = await encode(mime, quality);
  if (result.type !== "image/webp") {
    mime = "image/jpeg";
    result = await encode(mime, quality);
  }

  while (result.size > maxBytes && quality > 0.35) {
    quality = Math.max(0.35, quality - 0.12);
    result = await encode(mime, quality);
  }

  // If still above maxBytes at low quality, downscale dimensions once more
  if (result.size > maxBytes) {
    const shrinkCanvas = document.createElement("canvas");
    shrinkCanvas.width = Math.max(320, Math.round(width * 0.7));
    shrinkCanvas.height = Math.max(240, Math.round(height * 0.7));
    const sctx = shrinkCanvas.getContext("2d");
    if (sctx) {
      sctx.drawImage(canvas, 0, 0, shrinkCanvas.width, shrinkCanvas.height);
      result = await new Promise<Blob>((resolve, reject) => {
        shrinkCanvas.toBlob(
          (blob) =>
            blob ? resolve(blob) : reject(new Error("Downscaled compression failed.")),
          mime,
          0.6
        );
      });
    }
  }

  return result;
}

/**
 * Alias matching Phase 2 specification for compressing citizen scrap images (< 800 KB).
 */
export async function compressScrapImage(
  file: File,
  maxKB = 800
): Promise<Blob> {
  return compressImageToWebP(file, maxKB, 0.85);
}

/**
 * Upload compressed scrap photo to Supabase Storage (`scrap-photos/pickups/...`).
 * Throws an explicit error when Supabase is misconfigured or upload fails.
 */
export async function uploadScrapPhotoToSupabase(
  blob: Blob,
  filename: string
): Promise<string> {
  if (!supabase) {
    throw new Error(
      "Supabase Storage is not configured (missing NEXT_PUBLIC_SUPABASE_ANON_KEY). Photo upload cannot continue."
    );
  }

  const safeName = filename
    .replace(/[^a-zA-Z0-9._-]/g, "_")
    .replace(/\.+$/, "");
  const ext = blob.type === "image/jpeg" ? "jpg" : "webp";
  const baseName = safeName.replace(/\.(webp|jpe?g|png)$/i, "") || "scrap";
  const uniqueSuffix = `${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
  const uploadPath = `pickups/${uniqueSuffix}_${baseName}.${ext}`;

  const { error } = await supabase.storage
    .from("scrap-photos")
    .upload(uploadPath, blob, {
      contentType: blob.type || "image/webp",
      cacheControl: "3600",
      upsert: false,
    });

  if (error) {
    throw new Error(`Supabase photo upload failed: ${error.message}`);
  }

  const { data: publicUrlData } = supabase.storage
    .from("scrap-photos")
    .getPublicUrl(uploadPath);

  if (!publicUrlData?.publicUrl) {
    throw new Error("Supabase did not return a public URL for the uploaded photo.");
  }

  return publicUrlData.publicUrl;
}
