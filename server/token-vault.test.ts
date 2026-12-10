import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { decryptPilotToken, encryptPilotToken } from "./_core/token-vault";

const KEY_ENV = "PILOT_TOKEN_ENCRYPTION_KEY";
const originalKey = process.env[KEY_ENV];

describe("Pilot token vault", () => {
  beforeEach(() => {
    process.env[KEY_ENV] = "ab".repeat(32);
  });

  afterEach(() => {
    if (originalKey === undefined) delete process.env[KEY_ENV];
    else process.env[KEY_ENV] = originalKey;
  });

  it("encrypts tokens at rest and returns the original only after decrypting", () => {
    const token = "pilot_test_token_value_123";
    const ciphertext = encryptPilotToken(token);

    expect(ciphertext).not.toContain(token);
    expect(ciphertext.startsWith("v1.")).toBe(true);
    expect(decryptPilotToken(ciphertext)).toBe(token);
  });

  it("uses a fresh nonce for every encryption", () => {
    const token = "pilot_test_token_value_123";
    expect(encryptPilotToken(token)).not.toBe(encryptPilotToken(token));
  });

  it("rejects tampered ciphertext", () => {
    const ciphertext = encryptPilotToken("pilot_test_token_value_123");
    expect(() => decryptPilotToken(`${ciphertext.slice(0, -1)}x`)).toThrow(
      "Stored token could not be decrypted."
    );
  });

  it("returns null for legacy rows without encrypted token material", () => {
    expect(decryptPilotToken(null)).toBeNull();
  });

  it("fails closed when the server encryption key is missing or malformed", () => {
    delete process.env[KEY_ENV];
    expect(() => encryptPilotToken("pilot_test_token_value_123")).toThrow(
      `${KEY_ENV} must be a 32-byte hexadecimal key.`
    );
  });
});
