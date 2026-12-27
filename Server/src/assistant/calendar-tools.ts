import {
  AssistantEntry,
  defineSignal,
  InboxDoc,
  type ToolExecutionApi,
  type ToolExecutionResult,
  type ToolRegistration,
} from "@earendil-works/pi-durable";
import type { Context } from "@earendil-works/chord/context";
import { arr, obj, str } from "@earendil-works/pi-schema";
import { z } from "zod";
import { PhoneReply } from "../contract";
import {
  CalendarRange,
  type Call,
  callsIn,
  QUESTION,
  READ_CALENDAR,
  textOf,
  ToolDetails,
} from "./transcript";

export const PHONE_KEY = "reply";
export const PhoneSignal = defineSignal({
  name: "perula.phone-reply",
  version: 1,
  schema: obj({ json: str() }),
});

/** What the phone's wait ends with: the phone's reply, or word that the person has moved on to another question. */
const PhoneWait = z.union([PhoneReply, z.literal("superseded")]);
export type PhoneWait = z.infer<typeof PhoneWait>;

const PHONE_WAIT_MS = 10 * 60 * 1000;
const RECENT_ENTRIES = 60;
const LARGEST_READ = 45_000;
const encoder = new TextEncoder();

const Range = obj({ from: str(), to: str() });

export const readCalendar: ToolRegistration<typeof Range, ToolDetails> = {
  name: READ_CALENDAR,
  description:
    "Read every event on the user's iPhone calendar between two moments, each written like 2026-12-22T00:00:00+09:00.",
  parameters: Range,
  replay: "safe",
  async execute(args, api, context) {
    const range = CalendarRange.safeParse(args);
    if (!range.success) {
      const { calls } = await latest(api, context);
      return {
        output: [
          {
            type: "text",
            text: "Write from and to like 2026-12-22T00:00:00+09:00, from before to.",
          },
        ],
        isError: true,
        control: { terminate: calls.some(isRead) },
      };
    }

    const signal = await api.readSignal(PhoneSignal, PHONE_KEY, context);
    if (signal?.kind === "expired") return ended("phoneSilent");
    if (signal === undefined) {
      if (await hasNewerQuestion(api, context)) return ended("superseded");
      return {
        kind: "sleep",
        signals: [PhoneSignal.key(PHONE_KEY)],
        until: api.now() + PHONE_WAIT_MS,
      };
    }
    const reply = PhoneWait.parse(JSON.parse(signal.value.json));
    if (reply === "superseded") return ended("superseded");
    if (reply.access === "denied") return ended("calendarDenied");

    const events = fitting(
      reply.events.map((event, index) => ({ id: `${api.taskId}-${index + 1}`, ...event })),
    );
    const isComplete = reply.isComplete && events.length === reply.events.length;
    return {
      output: [{ type: "text", text: JSON.stringify({ isComplete, events }) }],
      details: { kind: "read", events },
    };
  },
};

const Shown = obj({ ids: arr(str()) });

export const showEvents: ToolRegistration<typeof Shown, ToolDetails> = {
  name: "show_events",
  description:
    "Show events as a list under your answer. Call it in the same turn as the answer, with the ids of the events the answer is about. Without events, don't call it.",
  parameters: Shown,
  replay: "safe",
  async execute({ ids }, api, context) {
    const { items, text, calls } = await latest(api, context);
    const read = items.flatMap((entry) => {
      const details = ToolDetails.safeParse(toolDetails(entry.model));
      return details.success && details.data.kind === "read" ? details.data.events : [];
    });
    const shown = read.filter((event) => ids.includes(event.id));
    const isAnswered = text !== "";
    return {
      output: [{ type: "text", text: isAnswered ? "Shown." : "Shown. Now write the answer." }],
      details: { kind: "shown", events: shown },
      control: { terminate: isAnswered || calls.some(isRead) },
    };
  },
};

export function phoneWait(value: PhoneWait): { json: string } {
  return { json: JSON.stringify(value) };
}

function toolDetails(model: readonly { role: string }[] | undefined): unknown {
  const message = model?.[0];
  return message !== undefined && "details" in message ? message.details : undefined;
}

type Why = Extract<ToolDetails, { kind: "ended" }>["why"];

function ended(why: Why): ToolExecutionResult<ToolDetails> {
  return {
    output: [{ type: "text", text: "The calendar was not read." }],
    details: { kind: "ended", why },
    control: { terminate: true },
  };
}

/**
 * The newest entries, newest first, and what the model said and called in the turn that is running. A turn ends only
 * when every tool in it says so, so a tool beside a read of the calendar says so and leaves it to the read.
 */
async function latest(api: ToolExecutionApi<ToolDetails>, context: Context) {
  const { items } = await api.commit(
    (tx) =>
      tx.scanEntries({ conversationId: api.conversationId, order: "descending" }, RECENT_ENTRIES),
    context,
  );
  const turn = items.find((entry) => AssistantEntry.is(entry))?.model;
  return { items, text: textOf(turn), calls: callsIn(turn) };
}

function isRead(call: Call): boolean {
  return call.name === READ_CALENDAR && CalendarRange.safeParse(call.arguments).success;
}

/** As many events as reach the model whole: Pi cuts a tool's output at 50 KB, wherever that falls. */
function fitting<T>(events: T[]): T[] {
  let size = 0;
  const end = events.findIndex(
    (event) => (size += encoder.encode(JSON.stringify(event)).length + 1) > LARGEST_READ,
  );
  return end === -1 ? events : events.slice(0, end);
}

/** A question sent while this one was being answered waits in the inbox, and would wait as long as the phone does. */
async function hasNewerQuestion(
  api: ToolExecutionApi<ToolDetails>,
  context: Context,
): Promise<boolean> {
  const inbox = await api.snapshot(InboxDoc, api.conversationId, context);
  return inbox?.items.some((item) => item.entry?.kind === QUESTION) ?? false;
}
