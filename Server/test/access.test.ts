import { env, exports } from "cloudflare:workers";
import { describe, expect, it } from "vitest";
import { CHECKER, sessionFor } from "../src/signin";
import { claudeSaw, Phone } from "./phone";

const NONCE = "a-nonce-of-the-phone";
const HASHED = new Uint8Array(
  await crypto.subtle.digest("SHA-256", new TextEncoder().encode(NONCE)),
).toHex();

async function signIn(claims: Record<string, string> = {}, nonce = NONCE): Promise<Response> {
  const token = await fetch(
    `https://test.invalid/apple-token?${String(
      new URLSearchParams({
        sub: "person",
        aud: "com.marromugi.perula",
        nonce: HASHED,
        exp: String(Math.floor(Date.now() / 1000) + 600),
        ...claims,
      }),
    )}`,
  );
  return exports.default.fetch("https://perula.test/v1/sessions", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ identityToken: await token.text(), nonce }),
  });
}

describe("signing in with Apple", () => {
  it("opens the person's own conversation", async () => {
    const sub = crypto.randomUUID();
    await new Phone(`apple:${sub}`).ask("こんにちは");
    const { token } = await (await signIn({ sub })).json<{ token: string }>();
    const response = await exports.default.fetch("https://perula.test/v1/conversation", {
      headers: { authorization: `Bearer ${token}` },
    });
    expect(await response.json()).toMatchObject({ exchanges: [{ text: "こんにちは" }] });
  });

  it("takes a token from a clock a little ahead of ours", async () => {
    expect((await signIn({ iat: String(Math.floor(Date.now() / 1000) + 60) })).status).toBe(200);
  });

  it("lasts 180 days", async () => {
    const daysAgo = (days: number) =>
      sessionFor("apple:x", env.SESSION_SECRET, Date.now() - days * 24 * 60 * 60 * 1000);
    const read = async (token: string) =>
      (await new Phone().call("GET", "/v1/conversation", undefined, token)).status;
    expect([await read(await daysAgo(179)), await read(await daysAgo(181))]).toEqual([200, 401]);
  });

  it.each([
    ["for another app", { aud: "com.example.other" }],
    ["from someone other than Apple", { iss: "https://example.com" }],
    ["signed with another key", { forged: "yes" }],
    ["that has ended", { exp: "1000000000" }],
    ["made for another attempt", { nonce: "0".repeat(64) }],
  ])("refuses a token %s", async (_, claims) => {
    const response = await signIn(claims);
    expect([response.status, await response.json()]).toEqual([401, { code: "signedOut" }]);
  });

  it.each(["x.y.z", `${btoa('{"alg":"HS256","typ":"JWT"}')}.${btoa("null")}.x`])(
    "refuses what is no token at all: %s",
    async (token) => {
      expect((await new Phone().call("GET", "/v1/conversation", undefined, token)).status).toBe(
        401,
      );
      const response = await exports.default.fetch("https://perula.test/v1/sessions", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ identityToken: token, nonce: NONCE }),
      });
      expect(response.status).toBe(401);
    },
  );
});

describe("without a session", () => {
  const ask = (mark: string, headers: Record<string, string>) =>
    exports.default.fetch("https://perula.test/v1/messages", {
      method: "POST",
      headers: { "content-type": "application/json", ...headers },
      body: JSON.stringify({ id: crypto.randomUUID(), text: mark, timeZone: "Asia/Tokyo" }),
    });

  it.each([
    ["no token", async () => ({})],
    [
      "a token that is not ours",
      async () => ({ authorization: `Bearer ${await sessionFor("apple:x", "other")}` }),
    ],
    [
      "a session that has ended",
      async () => ({
        authorization: `Bearer ${await sessionFor("apple:x", env.SESSION_SECRET, 0)}`,
      }),
    ],
    [
      "the deploy check's secret for a person",
      async () => ({ authorization: `Bearer ${await sessionFor("apple:x", env.CHECK_SECRET)}` }),
    ],
  ])("refuses %s before anything reaches the model", async (_, headers) => {
    const mark = crypto.randomUUID();
    const response = await ask(mark, await headers());
    expect([response.status, await response.json()]).toEqual([401, { code: "signedOut" }]);
    expect(await claudeSaw(mark)).toEqual([]);
  });

  it.each([
    ["GET", "/v1/conversation"],
    ["DELETE", "/v1/conversation"],
    ["GET", `/v1/messages/${crypto.randomUUID()}/answer`],
    ["POST", `/v1/messages/${crypto.randomUUID()}/phone-requests/1/reply`],
  ])("refuses %s %s", async (method, path) => {
    const headers = { "content-type": "application/json" };
    expect(
      (await exports.default.fetch(`https://perula.test${path}`, { method, headers })).status,
    ).toBe(401);
  });
});

describe("the check after a deploy", () => {
  it("signs in with its own secret, as itself", async () => {
    expect(await new Phone(CHECKER, env.CHECK_SECRET).ask("こんにちは")).toMatchObject({
      state: "answered",
    });
  });
});

describe("a request that is not as agreed", () => {
  const valid = { id: crypto.randomUUID(), text: "こんにちは", timeZone: "Asia/Tokyo" };
  it.each([
    ["an id that is no UUID", { ...valid, id: "1" }],
    ["no words", { ...valid, text: "  " }],
    ["too many words", { ...valid, text: "あ".repeat(2001) }],
    ["an unknown time zone", { ...valid, timeZone: "Asia/Perula" }],
    ["broken JSON", "{"],
  ])("is refused: %s", async (_, body) => {
    const response = await new Phone().call("POST", "/v1/messages", body);
    expect([response.status, await response.json()]).toEqual([400, { code: "invalid" }]);
  });

  it("is refused when it is not sent as JSON", async () => {
    const token = await sessionFor("apple:x", env.SESSION_SECRET);
    const response = await exports.default.fetch("https://perula.test/v1/messages", {
      method: "POST",
      headers: { authorization: `Bearer ${token}`, "content-type": "text/plain" },
      body: JSON.stringify(valid),
    });
    expect(response.status).toBe(400);
  });

  it("is refused when it is too large to read", async () => {
    const response = await new Phone().call("POST", "/v1/messages", {
      ...valid,
      more: "a".repeat(1_100_000),
    });
    expect([response.status, await response.json()]).toEqual([413, { code: "tooLarge" }]);
  });

  it("is not found at an unknown path", async () => {
    const response = await new Phone().call("GET", "/v1/nothing");
    expect([response.status, await response.json()]).toEqual([404, { code: "notFound" }]);
  });
});
