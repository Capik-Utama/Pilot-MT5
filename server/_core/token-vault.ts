import { createCipheriv, createDecipheriv, randomBytes } from "node:crypto";

const KEY_ENV = "PILOT_TOKEN_ENCRYPTION_KEY";
const AAD = Buffer.from("pilot-mt5-token:v1", "utf8");

function encryptionKey(): Buffer {
  const hex = process.env[KEY_ENV] ?? "";
  if (!/^[0-9a-f]{64}$/i.test(hex)) {
    throw new Error(`${KEY_ENV} must be a 32-byte hexadecimal key.`);
  }
  return Buffer.from(hex, "hex");
}

export function encryptPilotToken(token: string): string {
  if (!token) throw new Error("Token must not be empty.");
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", encryptionKey(), iv);
  cipher.setAAD(AAD);
  const ciphertext = Buffer.concat([
    cipher.update(token, "utf8"),
    cipher.final(),
  ]);
  const tag = cipher.getAuthTag();
  return [
    "v1",
    iv.toString("base64url"),
    tag.toString("base64url"),
    ciphertext.toString("base64url"),
  ].join(".");
}

export function decryptPilotToken(value: string | null | undefined): string | null {
  if (!value) return null;
  const [version, encodedIv, encodedTag, encodedCiphertext, ...extra] =
    value.split(".");
  if (
    version !== "v1" ||
    !encodedIv ||
    !encodedTag ||
    !encodedCiphertext ||
    extra.length
  ) {
    throw new Error("Stored token ciphertext has an unsupported format.");
  }
  try {
    const iv = Buffer.from(encodedIv, "base64url");
    const tag = Buffer.from(encodedTag, "base64url");
    const ciphertext = Buffer.from(encodedCiphertext, "base64url");
    if (iv.length !== 12 || tag.length !== 16 || !ciphertext.length) {
      throw new Error("Invalid ciphertext fields.");
    }
    const decipher = createDecipheriv("aes-256-gcm", encryptionKey(), iv);
    decipher.setAAD(AAD);
    decipher.setAuthTag(tag);
    return Buffer.concat([
      decipher.update(ciphertext),
      decipher.final(),
    ]).toString("utf8");
  } catch {
    throw new Error("Stored token could not be decrypted.");
  }
}
