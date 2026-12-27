import { createCipheriv, createDecipheriv, hkdfSync, randomBytes } from "node:crypto";
import { z } from "zod";

// The same sealing as on the iPhone, for the one kind of companion whose words are opened here.

/** 32 bytes, as the iPhone writes a key. */
export const Key = z.object({
  bytes: z.base64().refine((text) => Buffer.from(text, "base64").length === 32),
});

export function derive(secret: Uint8Array, what: string, count = 32): Buffer {
  return Buffer.from(hkdfSync("sha256", secret, new Uint8Array(), `perula 1 ${what}`, count));
}

export function seal(value: unknown, key: Uint8Array, place: string): string {
  const nonce = randomBytes(12);
  const cipher = createCipheriv("chacha20-poly1305", key, nonce, { authTagLength: 16 });
  const plain = Buffer.from(JSON.stringify(value));
  cipher.setAAD(Buffer.from(place), { plaintextLength: plain.length });
  return Buffer.concat([nonce, cipher.update(plain), cipher.final(), cipher.getAuthTag()]).toString(
    "base64",
  );
}

/** Nothing for what was not sealed with this key at this place. */
export function open(sealed: string, key: Uint8Array, place: string): unknown {
  const bytes = Buffer.from(sealed, "base64");
  if (bytes.length < 28) return undefined;
  const opener = createDecipheriv("chacha20-poly1305", key, bytes.subarray(0, 12), {
    authTagLength: 16,
  });
  opener.setAAD(Buffer.from(place), { plaintextLength: bytes.length - 28 });
  opener.setAuthTag(bytes.subarray(-16));
  try {
    return JSON.parse(
      Buffer.concat([opener.update(bytes.subarray(12, -16)), opener.final()]).toString(),
    );
  } catch {
    return undefined;
  }
}
