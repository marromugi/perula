import { randomBytes } from "node:crypto";
import {
  AuthorizationError,
  CimdFetchError,
  OAuthProvider,
  type OAuthHelpers,
  type OAuthResourceAuth,
} from "@cloudflare/workers-oauth-provider";
import { createMcpHandler } from "@modelcontextprotocol/server";
import { z } from "zod";
import { doorPage, languageOf, troublePage } from "./page";
import { safeAsKv } from "./safe";
import { derive, Key, open } from "./sealed";
import { type Pass, shelves } from "./shelf";
import { toolsFor } from "./tools";

const READ = "read";
const WRITE = "write";
const Note = z.object({ space: z.string(), key: Key });
const Form = z.object({
  handle: z.string(),
  secret: z.string().regex(/^[\w-]{43}$/),
  decision: z.enum(["deny"]).optional(),
});

export const doorOf = (secret: string) =>
  derive(Buffer.from(secret, "base64url"), "agent door", 16).toString("hex");
/** Who the agent is among the people of a space. */
export const agentAt = (door: string) => `agent:${door}`;

const log = (line: { event: string; [what: string]: string | number }) =>
  console.log(JSON.stringify(line));
/** The library warns with addresses that anybody can make up. What is worth keeping is logged here instead. */
console.warn = () => undefined;

/** On one line, without marks that turn the direction of the text around. */
const plain = (text: string) => text.replace(/[\p{C}\s]+/gu, " ").trim();
/** Whose an address is stands at its end. */
const endOf = (host: string) => (host.length > 120 ? `…${host.slice(-119)}` : host);

const html = (page: string, headers = new Headers(), status = 200) => {
  headers.set("content-type", "text/html; charset=utf-8");
  headers.set("cache-control", "no-store");
  return new Response(page, { status, headers });
};

async function authorize(
  request: Request,
  env: Env & { OAUTH_PROVIDER: OAuthHelpers },
  ctx: ExecutionContext,
): Promise<Response> {
  const oauth = env.OAUTH_PROVIDER;
  const url = new URL(request.url);
  const language = languageOf(request);
  const asked = url.pathname.match(/^\/authorize\/door\/([0-9a-f]{32})$/)?.[1];
  if (asked) {
    const door = ctx.exports.AgentDoor.getByName(asked);
    return new Response(null, {
      status: { ready: 204, waiting: 202, over: 404 }[await door.look()],
    });
  }
  try {
    if (request.method === "GET") {
      const wanted = await oauth.parseAuthRequest(request);
      const who = await oauth.describeConsent(wanted);
      const { handle, headers } = await oauth.beginConsent(wanted);
      const name = plain(who.clientName).slice(0, 60) || (who.clientDomain ?? who.redirectHost);
      const secret = randomBytes(32).toString("base64url");
      const id = doorOf(secret);
      await ctx.exports.AgentDoor.getByName(id).wait({
        name,
        host: endOf(who.redirectHost),
        isVerified: who.clientDomain !== undefined && !who.redirectIsLoopback,
        isLocal: who.redirectIsLoopback,
      });
      return html(doorPage(language, { ...who, clientName: name }, handle, secret, id), headers);
    }
    const isForm =
      request.method === "POST" &&
      request.headers.get("content-type")?.startsWith("application/x-www-form-urlencoded");
    const form = Form.safeParse(
      isForm ? Object.fromEntries(new URLSearchParams(await request.text())) : undefined,
    );
    if (!form.success) return html(troublePage(language, "again"), undefined, 400);
    const { handle, secret, decision } = form.data;
    const id = doorOf(secret);
    const door = ctx.exports.AgentDoor.getByName(id);
    const stop = async () => {
      // Only the browser that opened the page can stop it.
      const denied = await oauth.denyConsent(request, handle);
      await door.close();
      return new Response(null, { status: 302, headers: denied.headers });
    };
    const letIn = decision === "deny" ? undefined : await door.take();
    if (!letIn) return await stop();
    // Sent twice, the page goes on once.
    if (letIn === "taken") return html(troublePage(language, "again"), undefined, 400);
    try {
      // Ended since on the iPhone, it is no yes any more.
      if (!(await ctx.exports.SharedSpace.getByName(letIn.space).people(letIn.person)))
        return await stop();
      // The key is sealed until here, where the page brings the secret back, and goes on only inside the token.
      const note = Note.safeParse(
        open(letIn.note, derive(Buffer.from(secret, "base64url"), "agent note"), `agent ${id}`),
      );
      const approved = await oauth.approveConsent(request, handle, {
        scope: letIn.canWrite ? [READ, WRITE] : [READ],
      });
      if (!note.success) {
        await door.close();
        return html(troublePage(language, "unreadable"), undefined, 400);
      }
      const pass: Pass = { person: agentAt(id), space: note.data.space, key: note.data.key.bytes };
      const { redirectTo } = await oauth.completeAuthorization({
        request: approved.request,
        userId: id,
        metadata: {},
        scope: approved.request.scope,
        props: pass,
      });
      await door.done();
      approved.headers.set("location", redirectTo);
      return new Response(null, { status: 302, headers: approved.headers });
    } catch (error) {
      await door.giveBack();
      throw error;
    }
  } catch (error) {
    if (error instanceof AuthorizationError && error.redirectTo)
      return Response.redirect(error.redirectTo, 302);
    if (error instanceof CimdFetchError)
      log({ event: "agent_refused", status: 400, code: "app_not_described" });
    if (error instanceof AuthorizationError || error instanceof CimdFetchError)
      return html(troublePage(language, "again"), undefined, 400);
    throw error;
  }
}

async function mcp(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
  const { props, auth } = ctx as ExecutionContext & { props: Pass; auth: OAuthResourceAuth };
  if (!(await env.AGENT_CALLS.limit({ key: props.person })).success) return tooMany();
  // One request, one call: the limit counts requests, and the protocol has no batches any more.
  const asked = request.method === "POST" ? await request.text() : undefined;
  if (asked?.trimStart().startsWith("[")) return new Response(null, { status: 400 });
  const found = await shelves(props, (id) => ctx.exports.SharedSpace.getByName(id));
  // Ended on the iPhone, its token opens nothing any more, and nothing of it is kept.
  if (!found) await ctx.exports.AgentSafe.getByName(auth.userId ?? "").forget();
  if (!found)
    return new Response(null, {
      status: 401,
      headers: {
        "www-authenticate": `Bearer error="invalid_token", resource_metadata="${new URL(request.url).origin}/.well-known/oauth-protected-resource/mcp"`,
      },
    });
  return createMcpHandler(() => toolsFor(found, auth.scope.includes(WRITE))).fetch(
    asked === undefined ? request : new Request(request, { body: asked }),
  );
}

const tooMany = () => new Response(null, { status: 429, headers: { "retry-after": "60" } });
const isPage = (path: string) => /^\/authorize(?:\/|$)/.test(path);
const limitOf = (path: string, env: Env) =>
  isWayIn(path) ? env.WAY_IN : /^\/mcp(?:\/|$)/.test(path) ? env.AGENT_ADDRESS : undefined;
const isWayIn = (path: string) => /^\/(?:authorize|oauth)(?:\/|$)/.test(path);

/** Everything outside agents come in by, in front of what the iPhone uses. */
export function withWayIn(app: {
  fetch: (request: Request, env: Env, ctx: ExecutionContext) => Response | Promise<Response>;
}) {
  return {
    async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
      const { origin, pathname } = new URL(request.url);
      const limit = limitOf(pathname, env);
      if (
        limit &&
        !(await limit.limit({ key: request.headers.get("cf-connecting-ip") ?? "" })).success
      )
        return tooMany();
      const provider = new OAuthProvider<Env & { OAUTH_KV: KVNamespace }>({
        apiRoute: "/mcp",
        apiHandler: { fetch: mcp },
        defaultHandler: {
          fetch: (inner: Request, all: Env, context: ExecutionContext) =>
            isPage(new URL(inner.url).pathname)
              ? authorize(inner, all as Env & { OAUTH_PROVIDER: OAuthHelpers }, context)
              : app.fetch(inner, all, context),
        },
        authorizeEndpoint: "/authorize",
        tokenEndpoint: "/oauth/token",
        scopesSupported: [READ, WRITE],
        requiredScopes: [READ],
        resourceMetadata: { resource: `${origin}/mcp`, authorization_servers: [origin] },
        // Only an app that a site vouches for: nobody comes in under a name they made up.
        clientIdMetadataDocumentEnabled: true,
        onError: ({ status, code }) => log({ event: "agent_refused", status, code }),
      });
      try {
        return await provider.fetch(
          request,
          { ...env, OAUTH_KV: safeAsKv(ctx.exports.AgentSafe) },
          ctx,
        );
      } catch (error) {
        // The message may hold what the person wrote, so only the kind of error is logged.
        log({
          event: "request_failed",
          path: pathname.split("/", 2).join("/"),
          error: error instanceof Error ? error.name : "unknown",
        });
        return new Response(null, { status: 500 });
      }
    },
  };
}
