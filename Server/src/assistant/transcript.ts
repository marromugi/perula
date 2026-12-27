import type { ConversationView, EntryRecord } from "@earendil-works/pi-durable";
import { z } from "zod";
import { type Answer, CalendarEvent, type Exchange, PhoneRequest } from "../contract";

export const READ_CALENDAR = "read_calendar";
export const CalendarRange = PhoneRequest.pick({ from: true, to: true }).refine(
  ({ from, to }) => Date.parse(from) < Date.parse(to),
);

/** The kinds of entry that start an exchange: what the person sent, and what came from anywhere else. */
export const QUESTION = "perula.question";
export const OUTSIDE = "perula.outside";

export const Opening = z.object({ id: z.string(), text: z.string(), sentAt: z.string() });
export type Opening = z.infer<typeof Opening>;

const KnownEvent = CalendarEvent.extend({ id: z.string() });
export const ToolDetails = z.discriminatedUnion("kind", [
  z.object({ kind: z.literal("read"), events: z.array(KnownEvent) }),
  z.object({ kind: z.literal("shown"), events: z.array(KnownEvent) }),
  z.object({
    kind: z.literal("ended"),
    why: z.enum(["calendarDenied", "phoneSilent", "superseded"]),
  }),
]);
export type ToolDetails = z.infer<typeof ToolDetails>;

const Content = z.object({
  role: z.string(),
  stopReason: z.string().optional(),
  content: z.array(z.looseObject({ type: z.string() })),
  details: z.unknown().optional(),
});
const Text = z.object({ type: z.literal("text"), text: z.string() });
const ToolCall = z.object({
  type: z.literal("toolCall"),
  id: z.string(),
  name: z.string(),
  arguments: z.unknown().optional(),
});
export type Call = z.infer<typeof ToolCall>;

const Slot = z.object({
  callId: z.string(),
  name: z.string(),
  status: z.string(),
  taskId: z.number().optional(),
});
const Live = z.object({
  run: z.unknown().optional(),
  generation: z.object({ message: z.unknown().optional() }).optional(),
  tools: z.array(Slot).optional(),
});
type View = Pick<ConversationView, "entries" | "docs">;

/** The exchanges in a view of the conversation, oldest first, with the last answer as far as it has come. */
export function exchangesIn({ entries, docs }: View): Exchange[] {
  const exchanges: Exchange[] = [];
  let ranges = new Map<string, unknown>();
  let ended: Answer["state"] | undefined;
  let hasRead = false;
  for (const entry of entries) {
    if (entry.kind === QUESTION || entry.kind === OUTSIDE) {
      const { id, text, sentAt } = Opening.parse(entry.data);
      const answer: Answer = { state: "unanswered", text: "", events: [] };
      exchanges.push({
        id,
        author: entry.kind === QUESTION ? "person" : "outside",
        text,
        sentAt,
        answer,
      });
      ranges = new Map();
      ended = undefined;
      hasRead = false;
      continue;
    }
    const answer = exchanges.at(-1)?.answer;
    if (!answer) continue;
    for (const [id, range] of addTo(answer, entry)) ranges.set(id, range);
    // Whatever the model says around a read that got nothing, it did not see the calendar.
    ended ??= endOf(entry);
    hasRead ||= detailsOf(entry)?.kind === "read";
    if (ended) Object.assign(answer, { state: ended, text: "", events: [] } satisfies Answer);
  }
  const last = exchanges.at(-1);
  const live = Live.parse(docs["pi.live"] ?? {});
  if (last && live.run !== undefined)
    addLive(last.answer, live, ranges, hasRead && ended === undefined);
  return exchanges;
}

/** Calendar reads of the running answer that have not ended, by the task that waits for the phone. */
export function openCalendarReads({ docs }: View): string[] {
  const { tools = [] } = Live.parse(docs["pi.live"] ?? {});
  return tools
    .filter(
      (slot) => slot.name === READ_CALENDAR && slot.status !== "done" && slot.taskId !== undefined,
    )
    .map((slot) => String(slot.taskId));
}

/** The tools a message calls. */
export function callsIn(model: unknown): Call[] {
  const messages = z.array(Content).safeParse(model);
  if (!messages.success) return [];
  return messages.data
    .flatMap((message) => message.content)
    .flatMap((part) => ToolCall.safeParse(part).data ?? []);
}

export function textOf(model: unknown): string {
  const messages = z.array(Content).safeParse(model);
  if (!messages.success) return "";
  return messages.data
    .flatMap((message) => message.content)
    .flatMap((part) => Text.safeParse(part).data?.text ?? [])
    .join("")
    .trim();
}

function addTo(answer: Answer, entry: EntryRecord): [string, unknown][] {
  const message = Content.safeParse(entry.model?.[0]).data;
  if (message?.role === "assistant") {
    if (["error", "aborted", "length"].includes(message.stopReason ?? "")) return [];
    const text = textOf(entry.model);
    const reads = message.content.flatMap((part) => {
      const call = ToolCall.safeParse(part).data;
      return call?.name === READ_CALENDAR
        ? [[call.id, call.arguments] satisfies [string, unknown]]
        : [];
    });
    // What is written beside a read of the calendar is the model thinking aloud, before it knows the answer.
    if (reads.length > 0) {
      answer.state = "unanswered";
      return reads;
    }
    answer.text = joined(answer.text, text);
    answer.state = text !== "" ? "answered" : "unanswered";
    return [];
  }
  const details = detailsOf(entry);
  if (details?.kind === "shown") {
    answer.events = inOrder([
      ...answer.events,
      ...details.events.map((event) => CalendarEvent.parse(event)),
    ]);
  }
  return [];
}

function detailsOf(entry: EntryRecord): ToolDetails | undefined {
  return ToolDetails.safeParse(Content.safeParse(entry.model?.[0]).data?.details).data;
}

/** Why a read of the calendar got nothing, or undefined for any other entry. */
export function howReadEnded(
  entry: EntryRecord,
): Extract<ToolDetails, { kind: "ended" }>["why"] | undefined {
  const details = detailsOf(entry);
  return details?.kind === "ended" ? details.why : undefined;
}

function endOf(entry: EntryRecord): Answer["state"] | undefined {
  const why = howReadEnded(entry);
  if (why === undefined) return undefined;
  return why === "calendarDenied" ? "calendarDenied" : "unanswered";
}

/** By when they start, and each once: the model can show an event again, or read it twice. */
function inOrder(events: CalendarEvent[]): CalendarEvent[] {
  const unique = new Map(
    events.map((event) => [JSON.stringify([event.title, event.start, event.end]), event]),
  );
  return [...unique.values()].toSorted((a, b) => Date.parse(a.start) - Date.parse(b.start));
}

function addLive(
  answer: Answer,
  live: z.infer<typeof Live>,
  ranges: Map<string, unknown>,
  isAnswering: boolean,
): void {
  answer.state = "working";
  // Before the calendar has been read, the words being written are likely to stand beside a read. After it they are the
  // answer, unless the model reads once more: then they are seen for a moment, which is the price of seeing it grow.
  if (isAnswering) answer.text = joined(answer.text, textOf([live.generation?.message]));
  const waiting = live.tools?.find(
    (slot) => slot.name === READ_CALENDAR && slot.status === "sleeping",
  );
  if (!waiting) return;
  answer.state = "waitingForPhone";
  const range = CalendarRange.parse(ranges.get(waiting.callId));
  answer.phoneRequest = { id: String(waiting.taskId), ...range };
}

function joined(before: string, after: string): string {
  return before && after ? `${before}\n\n${after}` : before || after;
}
