import { isDeepStrictEqual } from "node:util";
import { env, exports } from "cloudflare:workers";
import { z } from "zod";
import { Answer, type CalendarEvent, Conversation, type PhoneReply } from "../src/contract";
import { sessionFor } from "../src/signin";

// What an iPhone does, over HTTP.

export const DENTIST: CalendarEvent = {
  title: "歯医者",
  start: "2026-12-22T15:00:00+09:00",
  end: "2026-12-22T15:30:00+09:00",
  isAllDay: false,
};

export class Phone {
  constructor(
    readonly person = `apple:${crypto.randomUUID()}`,
    private readonly secret = env.SESSION_SECRET,
  ) {}

  async call(method: string, path: string, body?: unknown, bearer?: string): Promise<Response> {
    const token = bearer ?? (await sessionFor(this.person, this.secret));
    return exports.default.fetch(`https://perula.test${path}`, {
      method,
      headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
      ...(body !== undefined && { body: typeof body === "string" ? body : JSON.stringify(body) }),
    });
  }

  /** Sealed bytes, as they are. */
  async carry(path: string, sealed: Uint8Array<ArrayBuffer>, type = "application/octet-stream") {
    const token = await sessionFor(this.person, this.secret);
    return exports.default.fetch(`https://perula.test${path}`, {
      method: "PUT",
      headers: { authorization: `Bearer ${token}`, "content-type": type },
      body: sealed,
    });
  }

  send(text: string, id: string = crypto.randomUUID()): Promise<Response> {
    return this.call("POST", "/v1/messages", { id, text, timeZone: "Asia/Tokyo" });
  }

  async ask(text: string, id?: string): Promise<Answer> {
    return lastOf(await this.send(text, id));
  }

  reply(
    messageId: string,
    requestId: string | undefined,
    reply: Partial<PhoneReply>,
  ): Promise<Response> {
    const path = `/v1/messages/${messageId}/phone-requests/${requestId}/reply`;
    return this.call("POST", path, { access: "granted", events: [], isComplete: true, ...reply });
  }

  /** Asks about plans and answers the request for the calendar with these events. */
  async plans(
    text: string,
    events: CalendarEvent[],
    id: string = crypto.randomUUID(),
  ): Promise<Answer> {
    const waiting = await this.ask(text, id);
    return lastOf(await this.reply(id, waiting.phoneRequest?.id, { events }));
  }

  async exchanges(): Promise<Conversation["exchanges"]> {
    return exactly(Conversation, await (await this.call("GET", "/v1/conversation")).json())
      .exchanges;
  }
}
type Conversation = z.infer<typeof Conversation>;

/** Nothing may reach the phone that the contract doesn't name, and parsing alone would drop it without a word. */
function exactly<T>(schema: z.ZodType<T>, value: unknown): T {
  const parsed = schema.parse(value);
  if (!isDeepStrictEqual(parsed, value))
    throw new Error(`Not only what the contract names: ${JSON.stringify(value)}`);
  return parsed;
}

export const answersIn = (response: Response): Promise<Answer[]> => eventsIn(Answer, response);

export async function eventsIn<T>(schema: z.ZodType<T>, response: Response): Promise<T[]> {
  if (response.status !== 200) throw new Error(`HTTP ${response.status}: ${await response.text()}`);
  const events = (await response.text()).split("\n\n").filter((event) => event !== "");
  return events.map((event) => exactly(schema, JSON.parse(event.replace(/^data: /, ""))));
}

export async function lastOf(response: Response): Promise<Answer> {
  const last = (await answersIn(response)).at(-1);
  if (!last) throw new Error("The stream held no answer");
  return last;
}

/** Every request Claude got that has this text in it. One that was cut on its way fails only who asks for it. */
export async function claudeSaw(text: string): Promise<{ model: string; body: string }[]> {
  const all = z
    .array(z.string())
    .parse(await (await fetch("https://test.invalid/claude-requests")).json());
  const request = z.looseObject({ model: z.string() });
  return all
    .filter((body) => body.includes(text))
    .map((body) => ({ model: request.parse(JSON.parse(body)).model, body }));
}
