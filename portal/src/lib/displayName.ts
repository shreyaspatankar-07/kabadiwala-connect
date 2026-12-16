/**
 * Display-name helpers.
 *
 * The portal must never invent a person's identity: a real account shows the
 * name the backend returns (or a clean name derived from its own email prefix).
 * Only the explicit "1-Click Citizen Demo" button may use a canned demo name.
 */

/** Split an email local-part into readable words ("shreyas.patankar300" -> ["shreyas","patankar"]). */
function localPartWords(email: string): string[] {
  const localPart = (email.split("@")[0] || "").trim();
  return localPart
    .split(/[._+\-]+/)
    // Letters only (Latin + Devanagari), matching backend AuthService.derive_display_name.
    .map((word) => word.replace(/[^a-zA-Z\u0900-\u097F]/g, ""))
    .filter((word) => word.length > 0);
}

/**
 * Derive a clean title-cased display name from an email address.
 *
 * `shreyaspatankar300@gmail.com` -> `Shreyaspatankar`
 * `shreyas.patankar@gmail.com`   -> `Shreyas Patankar`
 * `s_naik@example.com`           -> `S Naik`
 */
export function deriveDisplayName(email: string, fallback: string = "Kabadiwala Connect User"): string {
  const words = localPartWords(email || "");
  if (words.length === 0) return fallback;
  return words
    .map((word) => word.charAt(0).toUpperCase() + word.slice(1).toLowerCase())
    .join(" ");
}

/** Avatar initials: first letter of up to two name words ("Shreyas Patankar" -> "SP"). */
export function initialsOf(name: string | null | undefined, fallback: string = "KC"): string {
  const words = (name || "")
    .trim()
    .split(/\s+/)
    .filter((word) => word.length > 0);
  if (words.length === 0) return fallback;
  if (words.length === 1) return words[0].slice(0, 2).toUpperCase();
  return (words[0].charAt(0) + words[1].charAt(0)).toUpperCase();
}
