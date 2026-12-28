export function isValidEmail(email: unknown): email is string {
  if (typeof email !== "string") return false;
  const trimmed = email.trim();
  if (!trimmed || trimmed.includes(" ")) return false;
  const parts = trimmed.split("@");
  return parts.length === 2 && parts[0].length > 0 && parts[1].includes(".");
}

export function sanitizeLabel(input: unknown, maxLength = 40): string {
  if (typeof input !== "string") return "Proche";
  const trimmed = input.trim().slice(0, maxLength);
  return trimmed.length > 0 ? trimmed : "Proche";
}

/**
 * Construit un texte de notification ne révélant jamais les coordonnées GPS
 * sur l'écran verrouillé (exigence 4.7 du cahier des charges).
 */
export function buildSafeEmergencyNotificationPayload(eventType: string): {
  title: string;
  body: string;
} {
  switch (eventType) {
    case "manual_sos":
      return {
        title: "SafeTrack — Alerte SOS",
        body: "Une alerte SOS a été déclenchée. Ouvrez l'application pour consulter les détails.",
      };
    case "auto_fall_detected":
      return {
        title: "SafeTrack — Chute possible",
        body: "Une possible chute a été détectée et n'a pas été infirmée. Ouvrez l'application.",
      };
    default:
      return {
        title: "SafeTrack — Alerte",
        body: "Un événement de sécurité nécessite votre attention dans SafeTrack.",
      };
  }
}
