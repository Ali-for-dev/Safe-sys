import assert from "node:assert/strict";
import test from "node:test";
import {
  buildSafeEmergencyNotificationPayload,
  isValidEmail,
  sanitizeLabel,
} from "./validators";

test("isValidEmail validates basic email format", () => {
  assert.equal(isValidEmail("proche@example.com"), true);
  assert.equal(isValidEmail("invalid"), false);
  assert.equal(isValidEmail("bad email@example.com"), false);
  assert.equal(isValidEmail(null), false);
});

test("sanitizeLabel trims and falls back to default", () => {
  assert.equal(sanitizeLabel("  Maman  "), "Maman");
  assert.equal(sanitizeLabel("   "), "Proche");
});

test("notification payload never leaks GPS coordinates", () => {
  const sos = buildSafeEmergencyNotificationPayload("manual_sos");
  assert.match(sos.body, /alerte SOS/i);
  assert.doesNotMatch(sos.body, /\d+\.\d+/);

  const fall = buildSafeEmergencyNotificationPayload("auto_fall_detected");
  assert.match(fall.body, /chute/i);
  assert.doesNotMatch(fall.body, /\d+\.\d+/);
});
