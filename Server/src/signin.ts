import { decode, sign, verify, verifyWithJwks } from "hono/jwt";
import { z } from "zod";

/** Who the check after a deploy signs in as. */
export const CHECKER = "check:deploy";

const APPLE = "https://appleid.apple.com";
const SESSION_DAYS = 180;
const DAY_SECONDS = 24 * 60 * 60;

const AppleKeys = z.object({ keys: z.array(z.looseObject({ kid: z.string(), kty: z.string() })) });
const AppleClaims = z.object({ sub: z.string().min(1), exp: z.number(), nonce: z.string() });
const SessionClaims = z.object({ sub: z.string().min(1), exp: z.number() });

/** The person Apple says signed in, or undefined when the token isn't Apple's word for this app and this attempt. */
export async function personFromApple(
  identityToken: string,
  nonce: string,
  clientId: string,
): Promise<string | undefined> {
  const response = await fetch(`${APPLE}/auth/keys`);
  if (!response.ok) throw new Error(`Apple's keys could not be read: HTTP ${response.status}`);
  const { keys } = AppleKeys.parse(await response.json());
  const claims = await unlessRejected(identityToken, () =>
    verifyWithJwks(identityToken, {
      keys,
      allowedAlgorithms: ["RS256"],
      // Apple's clock may run a little ahead of ours, so the time of issue is not compared.
      verification: { iss: APPLE, aud: clientId, iat: false },
    }),
  );
  const parsed = AppleClaims.safeParse(claims);
  if (!parsed.success || parsed.data.nonce !== (await sha256(nonce))) return undefined;
  return `apple:${parsed.data.sub}`;
}

export async function sessionFor(
  person: string,
  secret: string,
  now = Date.now(),
): Promise<string> {
  const exp = Math.floor(now / 1000) + SESSION_DAYS * DAY_SECONDS;
  return sign({ sub: person, exp }, secret, "HS256");
}

/** The person a session token belongs to, or undefined when it is not one of ours or has ended. */
export async function personFromSession(
  token: string,
  secret: string,
): Promise<string | undefined> {
  const parsed = SessionClaims.safeParse(
    await unlessRejected(token, () => verify(token, secret, "HS256")),
  );
  return parsed.success ? parsed.data.sub : undefined;
}

async function unlessRejected<T>(token: string, check: () => Promise<T>): Promise<T | undefined> {
  try {
    // hono takes for granted that the claims are an object, and reads them before it checks who signed them.
    if (!z.looseObject({}).safeParse(decode(token).payload).success) return undefined;
    return await check();
  } catch (error) {
    // Every rejection hono throws is named Jwt…; its message holds the token, so it goes no further.
    if (error instanceof Error && error.name.startsWith("Jwt")) return undefined;
    throw error;
  }
}

async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return new Uint8Array(digest).toHex();
}
