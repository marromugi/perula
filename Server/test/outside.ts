import { generateKeyPairSync, type KeyObject, randomUUID } from "node:crypto";
import { sign } from "hono/jwt";
import { z } from "zod";

// Stands in for Apple and Claude, beyond the network, so that nothing in src/ knows it is being tested.

const Block = z.looseObject({
  type: z.string(),
  text: z.string().optional(),
  content: z.unknown().optional(),
});
const ClaudeRequest = z.looseObject({
  model: z.string(),
  output_config: z.looseObject({ format: z.unknown().optional() }).optional(),
  messages: z.array(z.object({ role: z.string(), content: z.union([z.string(), z.array(Block)]) })),
});
type Part =
  | { text: string }
  | { tool: string; input: unknown }
  | { block: Record<string, unknown> };

const FAKE_APPLE_KEY = "test-key";
const { publicKey, privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const stranger = generateKeyPairSync("rsa", { modulusLength: 2048 }).privateKey;
const claudeRequests: string[] = [];

export async function outside(request: Request): Promise<Response> {
  const url = new URL(request.url);
  switch (`${url.host}${url.pathname}`) {
    case "appleid.apple.com/auth/keys":
      return Response.json({
        keys: [{ ...publicKey.export({ format: "jwk" }), kid: FAKE_APPLE_KEY, alg: "RS256" }],
      });
    case "api.anthropic.com/v1/messages":
      return claude(await request.text(), request.headers);
    // An app that comes in from outside, as its own site describes it.
    case "agent.example.com/app":
      return Response.json({
        client_id: request.url,
        client_name: "Claude <b>Code</b>",
        redirect_uris: ["http://localhost/callback", "https://agent.example.com/back"],
        token_endpoint_auth_method: "none",
        grant_types: ["authorization_code", "refresh_token"],
        response_types: ["code"],
      });
    case "agent.example.com/hiding":
      return Response.json({
        client_id: request.url,
        client_name: "Cl\u202eaude\n".padEnd(90, "x"),
        redirect_uris: [
          `https://claude.ai.${"a".repeat(60)}.${"b".repeat(60)}.elsewhere.example.net/`,
        ],
        token_endpoint_auth_method: "none",
      });
    case "agent.example.com/nameless":
      return Response.json({
        client_id: request.url,
        client_name: "\u202e\u200b",
        redirect_uris: ["https://agent.example.com/back"],
        token_endpoint_auth_method: "none",
      });
    case "api.tavily.com/search":
      return search(await request.text(), request.headers.get("authorization"));
    case "shop.example.com/menya":
      return html(SHOP);
    case "shop.example.com/old":
      return new Response(
        Buffer.concat([
          Buffer.from('<meta charset="Shift_JIS"><p>'),
          // 金沢, as it was written before Unicode.
          Buffer.from([0x8b, 0xe0, 0x91, 0xf2]),
        ]),
        { headers: { "content-type": "text/html" } },
      );
    case "shop.example.com/drawn":
      return html('<title>空</title><div id="app"></div><script>draw()</script>');
    case "shop.example.com/long":
      return html(`<p>はじめ</p><p>${"あ".repeat(20_000)}</p><footer>おわり</footer>`);
    case "shop.example.com/endless":
      return html(`<p>${"a".repeat(3 * 1024 * 1024)}`);
    case "shop.example.com/moved":
      return new Response(null, { status: 302, headers: { location: "/menya" } });
    case "shop.example.com/inside":
      return new Response(null, { status: 302, headers: { location: "http://169.254.169.254/" } });
    case "shop.example.com/round":
      return new Response(null, { status: 302, headers: { location: "/round" } });
    case "shop.example.com/picture":
      return new Response("x", { headers: { "content-type": "image/png" } });
    case "shop.example.com/gone":
      return new Response("x", { status: 404 });
    case "test.invalid/apple-token":
      return new Response(await appleToken(url.searchParams));
    case "test.invalid/claude-requests":
      return Response.json(claudeRequests);
    default:
      return new Response(`Nothing stands in for ${url.host}`, { status: 599 });
  }
}

const html = (page: string) =>
  new Response(page, { headers: { "content-type": "text/html; charset=utf-8" } });
const SHOP = `<!doctype html><html><head><title>麺屋 &amp; 茶</title>
<style>p { color: red }</style><script>var hidden = "見えない";</script>
<script type="application/ld+json">{"@type":"Restaurant","address":"石川県金沢市見本町1-2-3"}</script>
<script type="application/ld+json">{"@type":"BreadcrumbList"}</script></head>
<body><svg/><svg><title/><a href="https://shop.example.com/svg"/></svg><h1>麺屋</h1><table><tr><th>定休日</th><td>月曜&nbsp;と 火曜</td></tr></table>
<a href="/access#map"><b>行き方</b></a><a href="http://127.0.0.1/">中</a><a href="https://other.example.net/?a=1&amp;b=2">よそ</a>
<noscript>JavaScript を有効にしてください</noscript></body></html>`;

/** What comes of a search is in its words. */
function search(body: string, key: string | null): Response {
  const { query, country } = z
    .object({ query: z.string(), country: z.string().optional() })
    .parse(JSON.parse(body));
  if (key !== "Bearer test-search") return new Response("no", { status: 401 });
  if (query.includes("使い切り")) return new Response("no", { status: 432 });
  if (query.includes("故障")) return new Response("no", { status: 500 });
  if (query.includes("化け")) return new Response("<p>");
  const content = `${country} の麺屋。${"あ".repeat(900)}`;
  return Response.json({
    results: query.includes("無い")
      ? []
      : [
          { title: "麺屋", url: "https://shop.example.com/menya", content, score: 1 },
          { title: "中", url: "http://127.0.0.1/", content, score: 1 },
        ],
  });
}

async function appleToken(claims: URLSearchParams): Promise<string> {
  const { forged, exp, iat, ...rest } = Object.fromEntries(claims);
  const key: KeyObject = forged ? stranger : privateKey;
  const jwk = { ...key.export({ format: "jwk" }), kty: "RSA", kid: FAKE_APPLE_KEY, alg: "RS256" };
  return sign(
    {
      iss: "https://appleid.apple.com",
      exp: Number(exp),
      ...(iat && { iat: Number(iat) }),
      ...rest,
    },
    jwk,
    "RS256",
  );
}

async function claude(body: string, headers: Headers): Promise<Response> {
  claudeRequests.push(body);
  const { model, messages, output_config: wanted } = ClaudeRequest.parse(JSON.parse(body));
  if (headers.get("x-api-key") !== "test-key")
    return Response.json(
      { type: "error", error: { type: "authentication_error" } },
      { status: 401 },
    );
  // It takes its thinking back only after the very words it came from, unless it may drop it.
  const mayDrop =
    body.includes('"prefix_mismatch_behavior":"drop_block"') &&
    headers.get("anthropic-beta")?.includes("thinking-binding-controls-2026-08-01");
  if (body.includes('"signature":"ほかの指示の後"') && !mayDrop)
    return Response.json(
      {
        type: "error",
        error: {
          type: "invalid_request_error",
          message: "The block is bound to a different conversation.",
        },
      },
      { status: 400 },
    );
  const last = messages.at(-1)?.content ?? "";
  const wordsOf = (content: typeof last) =>
    typeof content === "string" ? content : content.map((block) => block.text ?? "").join("");
  const asked = wordsOf(last);
  const question =
    messages
      .map((message) => wordsOf(message.content))
      .findLast((words) => words.includes("(Sent ")) ?? "";
  if (asked.includes("故障")) {
    return Response.json(
      { type: "error", error: { type: "invalid_request_error", message: "no" } },
      { status: 400 },
    );
  }
  if (
    asked.includes("混雑") &&
    claudeRequests.filter((body) => body.includes(asked.split("\n")[0] ?? "")).length === 1
  ) {
    return Response.json(
      { type: "error", error: { type: "overloaded_error", message: "busy" } },
      { status: 529 },
    );
  }
  if (wordsOf(messages[0]?.content ?? "").includes("本人が話し始めた所: "))
    return turned(model, messages);
  if (asked.startsWith("The app can't use this tool.")) {
    const said = wordsOf(messages[1]?.content ?? "");
    const begun = new TextEncoder().encode('{"id":');
    const json = { headers: { "content-type": "application/json" } };
    // It begins to answer, and never ends, or ends too soon, or is cut off.
    if (said.includes("待たせる"))
      return new Response(new ReadableStream({ start: (body) => body.enqueue(begun) }), json);
    if (said.includes("半分で終わる")) return new Response(begun, json);
    if (said.includes("切れる"))
      return new Response(
        new ReadableStream({
          start: (body) => body.enqueue(begun),
          pull: (body) => body.error(new TypeError("terminated")),
        }),
        json,
      );
    if (said.includes("混んで直せない"))
      return Response.json(
        { type: "error", error: { type: "overloaded_error", message: "busy" } },
        { status: 529 },
      );
    if (said.includes("直せない"))
      return Response.json(
        { type: "error", error: { type: "invalid_request_error", message: "no" } },
        { status: 400 },
      );
    return finished(model, said, said.split("直し:")[1] ?? "");
  }
  if (wordsOf(messages[0]?.content ?? "").includes("The person opened the chat from: "))
    return stream(
      model,
      [{ text: asked.split(/返事:|直し:/)[1] ?? "うん" }],
      asked.includes("ゆっくり"),
    );
  if (asked.startsWith("Pockets: ")) return finished(model, asked, looksFor(asked));
  if (wanted?.format)
    return finished(
      model,
      asked,
      asked.includes("moneyTemplate") ? forNotebook(asked) : reading(asked),
    );
  const spoken = messages
    .map((message) => wordsOf(message.content))
    .findLast((words) => words.startsWith("The person says: "));
  const isMending = asked !== spoken;
  if (spoken && isMending && spoken.includes("直せない"))
    return Response.json(
      { type: "error", error: { type: "invalid_request_error", message: "no" } },
      { status: 400 },
    );
  if (spoken)
    return finished(
      model,
      isMending ? spoken.replace("半端", "途切れる") : spoken,
      composed(spoken, isMending),
    );
  const results =
    typeof last === "string" ? [] : last.filter((block) => block.type === "tool_result");
  const parts = reply(
    asked,
    results.map((block) => JSON.stringify(block.content)),
    question,
  );
  return stream(model, parts, question.includes("ゆっくり"));
}

/** What Claude does at each step is written in the question, after "手順:", as a list. Asked again, it does the next. */
function turned(model: string, messages: z.infer<typeof ClaudeRequest>["messages"]): Response {
  const [first] = messages;
  const said = typeof first?.content === "string" ? "" : (first?.content.at(-1)?.text ?? "");
  const [, written] = said.split("手順:");
  const steps = written === undefined ? undefined : (JSON.parse(written) as Part[][]);
  return stream(
    model,
    steps ? (steps[Math.ceil((messages.length - 1) / 2)] ?? []) : [{ text: "うん" }],
    said.includes("ゆっくり"),
  );
}

function reading(asked: string): unknown {
  const places = asked.includes("ヤマネコ食堂") ? [{ name: "ヤマネコ食堂", area: "渋谷" }] : [];
  const [starts, ends] = asked.includes("催し") ? ["2026-12-30T18:30", "年末"] : [null, null];
  return {
    kind: asked.includes("形違い") ? "restaurant" : "place",
    name: places[0]?.name ?? null,
    summary: null,
    places,
    starts,
    ends,
    hours: null,
  };
}

/** What Claude would choose is in the name, as `inn/blue`. Any other name is passed over, and the last comes first. */
function looksFor(asked: string): unknown {
  const pockets = z
    .array(z.object({ number: z.number(), name: z.string() }))
    .parse(JSON.parse(asked.slice("Pockets: ".length)));
  const looks = pockets.flatMap(({ number, name }) => {
    const [icon, color] = name.split("/");
    return color === undefined ? [] : [{ number, icon, color }];
  });
  return { looks: looks.toReversed() };
}

/** What Claude would say is written in the request, or in the words of the picture, after "返事:". */
function forNotebook(asked: string): unknown {
  const given = z
    .object({ request: z.string().optional(), wordsInPicture: z.string().optional() })
    .parse(JSON.parse(asked.slice(asked.indexOf("{"))));
  const from =
    [given.request, given.wordsInPicture].find((words) => words?.includes("返事:")) ??
    '返事:{"words":"x"}';
  const said = JSON.parse(from.split("返事:")[1] ?? "{}") as Record<string, unknown>;
  return {
    does: "answer",
    notebook: null,
    proposal: null,
    values: [],
    items: [],
    words: null,
    ...said,
  };
}

/** What Claude would say is written after "返事:", and once it is asked to mend that, after "直し:". */
function composed(spoken: string, isMending: boolean): string {
  const [, first = '{"say":"うん","buttons":[]}', mended = first] = spoken.split(/返事:|直し:/);
  return isMending ? mended : first;
}

function finished(model: string, asked: string, found: unknown): Response {
  const words = typeof found === "string" ? found : JSON.stringify(found);
  const [text, stopped] = asked.includes("途切れる")
    ? [words.slice(0, 20), "max_tokens"]
    : [words, asked.includes("断る") ? "refusal" : "end_turn"];
  return Response.json({
    id: "msg_test",
    type: "message",
    role: "assistant",
    model,
    content: [{ type: "text", text }],
    stop_reason: stopped,
    stop_sequence: null,
    usage: { input_tokens: 10, output_tokens: 5 },
  });
}

const day = (from: number, to = from + 1) => ({
  tool: "read_calendar",
  input: { from: `2026-12-${from}T00:00:00+09:00`, to: `2026-12-${to}T00:00:00+09:00` },
});

function reply(asked: string, results: string[], question: string): Part[] {
  const result = results.join("");
  if (result.includes("Write from and to") && question.includes("ひとりごと"))
    return [{ text: "直して調べます。" }, day(22)];
  if (result.includes("Now write the answer")) return [{ text: "これです。" }];
  if (results.length > 0) {
    const events = [...result.matchAll(/\\"id\\":\\"([^"\\]+)\\",\\"title\\":\\"([^"\\]+)\\"/g)];
    const wanted = events.filter(([, , title]) => !title?.includes("関係ない"));
    if (wanted.length === 0) return [{ text: "予定はありません。" }];
    const show = { tool: "show_events", input: { ids: wanted.map(([, id]) => id) } };
    if (result.includes("無言")) return [show];
    return [{ text: `${wanted.map(([, , title]) => title).join("、")} です。` }, show];
  }
  if (asked.includes("ひとこと")) return [{ text: "調べます。" }, day(22)];
  if (asked.includes("同時")) return [day(22), { tool: "show_events", input: { ids: [] } }];
  if (asked.includes("片方だけ"))
    return [{ tool: "read_calendar", input: { from: "きょう", to: "あした" } }, day(22)];
  if (asked.includes("二日")) return [day(22), day(23)];
  if (asked.includes("逆の予定")) return [day(23, 22)];
  if (asked.includes("予定")) {
    const input = { from: "2026-12-22T00:00:00+09:00", to: "2026-12-23T00:00:00+09:00" };
    return [
      {
        tool: "read_calendar",
        input: asked.includes("変な日付") ? { from: "きょう", to: "あした" } : input,
      },
    ];
  }
  if (asked.includes("長すぎ")) return [{ text: "あふれるまで" }];
  if (asked.includes("何もなし")) return [];
  if (asked.includes("切れて")) return [{ text: "途中まで" }];
  return [{ text: "いまは予定のことだけ答えられます。" }];
}

const CUT = { type: "error", error: { type: "invalid_request_error", message: "cut" } };

function stream(model: string, parts: Part[], slowly: boolean): Response {
  const usage = {
    input_tokens: 10,
    cache_read_input_tokens: 200,
    cache_creation_input_tokens: 3000,
    output_tokens: 5,
  };
  const isTooLong = parts.some((part) => "text" in part && part.text.includes("あふれる"));
  const isRefused = parts.some((part) => "text" in part && part.text.includes("断る"));
  const stopReason = isTooLong
    ? "max_tokens"
    : isRefused
      ? "refusal"
      : parts.some((part) => "tool" in part)
        ? "tool_use"
        : "end_turn";
  const message = {
    id: `msg_${randomUUID()}`,
    type: "message",
    role: "assistant",
    model,
    content: [],
    usage,
  };
  const isGarbled = parts.some((part) => "text" in part && part.text.includes("文字化け"));
  const events: Record<string, unknown>[] = [
    { type: "message_start", message: { ...message, stop_reason: null, stop_sequence: null } },
    ...parts.flatMap((part, index) => block(part, index)),
    ...(parts.some((part) => "text" in part && part.text.includes("途中")) ? [CUT] : []),
    { type: "message_delta", delta: { stop_reason: stopReason, stop_sequence: null }, usage },
    { type: "message_stop" },
  ];
  const body = new ReadableStream<Uint8Array>({
    async start(controller) {
      for (const event of events) {
        if (slowly) await new Promise((resolve) => setTimeout(resolve, 150));
        controller.enqueue(
          new TextEncoder().encode(
            `event: ${String(event.type)}\ndata: ${JSON.stringify(event).slice(0, isGarbled && event.type === "content_block_delta" ? -2 : undefined)}\n\n`,
          ),
        );
      }
      controller.close();
    },
  });
  return new Response(body, { headers: { "content-type": "text/event-stream" } });
}

function block(part: Part, index: number): Record<string, unknown>[] {
  // Whole from the start, for what no test needs in pieces.
  if ("block" in part)
    return [
      { type: "content_block_start", index, content_block: part.block },
      { type: "content_block_stop", index },
    ];
  const pieces =
    "text" in part
      ? (part.text.match(/.{1,4}/gsu) ?? []).map((text) => ({ type: "text_delta", text }))
      : (JSON.stringify(part.input).match(/.{1,7}/gsu) ?? []).map((partial_json) => ({
          type: "input_json_delta",
          partial_json,
        }));
  const start =
    "text" in part
      ? { type: "text", text: "" }
      : { type: "tool_use", id: `toolu_${randomUUID()}`, name: part.tool, input: {} };
  return [
    { type: "content_block_start", index, content_block: start },
    ...pieces.map((delta) => ({ type: "content_block_delta", index, delta })),
    { type: "content_block_stop", index },
  ];
}
