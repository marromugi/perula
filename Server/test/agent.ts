import { createHash, randomBytes, randomUUID } from "node:crypto";
import { exports } from "cloudflare:workers";
import { expect } from "vitest";
import { doorOf } from "../src/agent/way-in";
import { derive, open, seal } from "../src/agent/sealed";
import { Phone } from "./phone";

export const HOME = "https://perula.test";
export const APP = "https://agent.example.com/app";
const REDIRECT = "http://localhost:4567/callback";
export const freshId = () => randomBytes(16).toString("hex");
let count = 0;
/** Each request comes from an address of its own, unless the test says otherwise, so that none meets the limit of another. */
export const go = (path: string, init?: RequestInit) => {
  const request = new Request(new URL(path, HOME), { redirect: "manual", ...init });
  if (!request.headers.has("cf-connecting-ip"))
    request.headers.set("cf-connecting-ip", `test-${++count}`);
  return exports.default.fetch(request);
};
export const json = async (response: Response) =>
  (await response.json()) as Record<string, unknown>;

/** The iPhone's side: it lets the agent in, and shows it projects. */
export class Shower {
  readonly phone = new Phone();
  readonly space = freshId();
  readonly key = randomBytes(32);
  private count = 0;
  async letIn(secret: string, canWrite: boolean) {
    const door = doorOf(secret);
    const note = seal(
      { space: this.space, key: { bytes: this.key.toString("base64") } },
      derive(Buffer.from(secret, "base64url"), "agent note"),
      `agent ${door}`,
    );
    return (
      await this.phone.call("PUT", `/v1/agents/${door}`, { space: this.space, note, canWrite })
    ).status;
  }
  async show(name: string, things: Record<string, string>[], brokenKey?: string) {
    const [space, key] = [freshId(), randomBytes(32)];
    expect(
      (await this.phone.call("POST", "/v1/spaces", { id: space, like: this.space })).status,
    ).toBe(204);
    await this.put(this.space, this.key, {
      id: freshId(),
      space,
      key: { bytes: brokenKey ?? key.toString("base64") },
      project: randomUUID().toUpperCase(),
      name,
    });
    await this.put(space, key, this.change("project", { name }));
    const ids = [];
    for (const fields of things) {
      const id = randomUUID().toUpperCase();
      ids.push(id);
      await this.put(space, key, this.change(`item:${id}`, { ...fields, by: "me" }));
    }
    return { space, key, ids };
  }
  change(item: string, fields: Record<string, string | null>) {
    return { item, fields, stamp: { count: ++this.count, by: "me" }, at: 1 };
  }
  put(space: string, key: Buffer, value: unknown) {
    return this.putAll(space, key, [value]);
  }
  async putAll(space: string, key: Buffer, values: unknown[]) {
    const put = await this.phone.call("POST", `/v1/spaces/${space}/entries`, {
      entries: values.map((value) => ({
        id: freshId(),
        sealed: seal(value, key, `space ${space}`),
      })),
    });
    expect(put.status).toBe(204);
  }
  async read(space: string, key: Buffer) {
    const { entries } = (await json(
      await this.phone.call("GET", `/v1/spaces/${space}/entries`),
    )) as { entries: { isMine: boolean; sealed: string }[] };
    return entries
      .filter((entry) => !entry.isMine)
      .map(
        (entry) =>
          open(entry.sealed, key, `space ${space}`) as {
            item: string;
            fields: Record<string, string>;
            stamp: { count: number };
          },
      );
  }
}

export async function connect(shower: Shower, canWrite = true) {
  const verifier = randomBytes(32).toString("base64url");
  const asked = new URLSearchParams({
    response_type: "code",
    client_id: APP,
    redirect_uri: REDIRECT,
    state: "s",
    scope: "read",
    resource: `${HOME}/mcp`,
    code_challenge_method: "S256",
    code_challenge: createHash("sha256").update(verifier).digest("base64url"),
  });
  const page = await go(`/authorize?${asked.toString()}`, {
    headers: { "accept-language": "ja-JP" },
  });
  expect(page.headers.get("cache-control")).toBe("no-store");
  const text = await page.text();
  expect(text).toContain(
    `href="perula://agent#${/name="secret" value="([^"]+)"/.exec(text)?.[1] ?? "?"}"`,
  );
  expect(text).toContain("Claude &#60;b&#62;Code");
  const secret = /name="secret" value="([^"]+)"/.exec(text)?.[1] ?? "";
  const handle = /name="handle" value="([^"]+)"/.exec(text)?.[1] ?? "";
  const cookie = (page.headers.get("set-cookie") ?? "").split(";")[0] ?? "";
  const look = async () => (await go(`/authorize/door/${doorOf(secret)}`)).status;
  expect(await look()).toBe(202);
  expect(await json(await shower.phone.call("GET", `/v1/agents/${doorOf(secret)}`))).toMatchObject({
    host: "localhost",
    isLocal: true,
    isVerified: false,
  });
  expect(await shower.letIn(secret, canWrite)).toBe(204);
  expect(await look()).toBe(204);
  const submit = (jar: string) =>
    go("/authorize", {
      method: "POST",
      headers: { cookie: jar, origin: HOME, "content-type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ handle, secret }),
    });
  // Not from another browser than the one that opened the page.
  expect((await submit("")).status).toBe(400);
  const back = await submit(cookie);
  const code = new URL(back.headers.get("location") ?? "x:").searchParams.get("code") ?? "";
  const token = await json(
    await go("/oauth/token", {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        grant_type: "authorization_code",
        code,
        client_id: APP,
        redirect_uri: REDIRECT,
        code_verifier: verifier,
        resource: `${HOME}/mcp`,
      }),
    }),
  );
  const send = (what: unknown) =>
    go("/mcp", {
      method: "POST",
      headers: {
        authorization: `Bearer ${String(token.access_token)}`,
        "content-type": "application/json",
        accept: "application/json, text/event-stream",
        "mcp-protocol-version": "2025-11-25",
      },
      body: typeof what === "string" ? what : JSON.stringify(what),
    });
  const goes = (init: RequestInit) =>
    go("/mcp", {
      ...init,
      headers: {
        authorization: `Bearer ${String(token.access_token)}`,
        "content-type": "application/json",
      },
    });
  const raw = (method: string, params: unknown = {}) =>
    send({ jsonrpc: "2.0", id: 1, method, params });
  const rpc = async (method: string, params?: unknown) => {
    const answer = await (await raw(method, params)).text();
    return (
      JSON.parse(answer.startsWith("{") ? answer : (/^data: (.*)$/m.exec(answer)?.[1] ?? "{}")) as {
        result: Record<string, unknown>;
      }
    ).result;
  };
  const use = async (name: string, args: unknown = {}) => {
    const result = (await rpc("tools/call", { name, arguments: args })) as {
      content: { text: string }[];
      isError?: boolean;
    };
    return result.isError
      ? { error: result.content[0]?.text }
      : (JSON.parse(result.content[0]?.text ?? "") as Record<string, unknown>);
  };
  const refresh = async () =>
    (
      await go("/oauth/token", {
        method: "POST",
        headers: { "content-type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({
          grant_type: "refresh_token",
          refresh_token: String(token.refresh_token),
          client_id: APP,
          resource: `${HOME}/mcp`,
        }),
      })
    ).status;
  return { go: goes, send, secret, raw, rpc, use, token, refresh };
}

export const ask = (more: Record<string, string>) =>
  go(
    `/authorize?${new URLSearchParams({ response_type: "code", client_id: APP, redirect_uri: REDIRECT, state: "s", scope: "read", resource: `${HOME}/mcp`, code_challenge_method: "S256", code_challenge: "a".repeat(43), ...more }).toString()}`,
  );
export const secretIn = async (page: Response) =>
  /name="secret" value="([^"]+)"/.exec(await page.text())?.[1] ?? "";
