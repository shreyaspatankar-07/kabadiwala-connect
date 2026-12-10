export interface DetectedLocation {
  lat: number;
  lng: number;
  address: string;
}

/**
 * Reverse-geocode coordinates into a readable street/city address via OpenStreetMap Nominatim.
 */
export async function reverseGeocodeCoordinates(
  lat: number,
  lng: number
): Promise<string> {
  try {
    const res = await fetch(
      `https://nominatim.openstreetmap.org/reverse?format=json&lat=${encodeURIComponent(
        lat
      )}&lon=${encodeURIComponent(lng)}&zoom=18&addressdetails=1`,
      {
        headers: {
          Accept: "application/json",
        },
      }
    );
    if (!res.ok) {
      return `${lat.toFixed(5)}, ${lng.toFixed(5)}`;
    }
    const data = await res.json();
    const addr = data?.address;
    if (addr && typeof addr === "object") {
      const locality =
        addr.road ||
        addr.pedestrian ||
        addr.suburb ||
        addr.neighbourhood ||
        addr.residential ||
        addr.village ||
        addr.town;
      const city =
        addr.city ||
        addr.town ||
        addr.state_district ||
        addr.county ||
        addr.district;
      const state = addr.state;
      const parts = [locality, city, state].filter(
        (p, idx, arr) => Boolean(p) && arr.indexOf(p) === idx
      );
      if (parts.length > 0) {
        return parts.join(", ");
      }
    }
    if (typeof data?.display_name === "string" && data.display_name.trim()) {
      return data.display_name
        .split(",")
        .slice(0, 3)
        .map((s: string) => s.trim())
        .filter(Boolean)
        .join(", ");
    }
  } catch {
    // Fallback to coordinate string if Nominatim cannot be reached
  }
  return `${lat.toFixed(5)}, ${lng.toFixed(5)}`;
}

/**
 * Request high-accuracy GPS position from the browser and reverse-geocode it.
 */
export async function detectCurrentAddress(): Promise<DetectedLocation> {
  if (typeof window === "undefined" || !navigator.geolocation) {
    throw new Error("Geolocation is not supported by this browser.");
  }

  const pos = await new Promise<GeolocationPosition>((resolve, reject) => {
    navigator.geolocation.getCurrentPosition(resolve, reject, {
      enableHighAccuracy: true,
      timeout: 12000,
      maximumAge: 0,
    });
  });

  const lat = parseFloat(pos.coords.latitude.toFixed(6));
  const lng = parseFloat(pos.coords.longitude.toFixed(6));
  const address = await reverseGeocodeCoordinates(lat, lng);

  return { lat, lng, address };
}
