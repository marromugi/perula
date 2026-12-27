import type { EntryRecord, RunEnd } from "@earendil-works/pi-durable";
import type { AssistantMessage } from "@earendil-works/pi-ai";
import { exchangesIn, howReadEnded, type ToolDetails } from "./transcript";

type HowReadEnded = Extract<ToolDetails, { kind: "ended" }>["why"];
type Unanswered = Extract<RunEnd, { kind: "unanswered" }>["reason"];

/** What is kept of an answer in the server's log. Nothing here may say what was asked, planned, or answered, or by whom. */
export type AnswerLine = {
  event: "answer";
  /** The id the iPhone gave the message, which its own log has too. */
  message: string;
  /** From when the message was taken in to the end of its answer, the wait for the iPhone included. */
  ms: number;
  model: string;
  /** Tokens, those read from or written to the cache included. */
  input: number;
  output: number;
  /** How often Claude was called, calls that failed included. */
  calls: number;
  outcome: "answered" | "dailyLimit" | "outOfRoom" | "empty" | HowReadEnded | Unanswered;
};

/** The line for each message that a run which has ended was about, given everything the run wrote. */
export function answerLines(
  entries: readonly EntryRecord[],
  end: RunEnd,
  now: number,
  model: string,
): AnswerLine[] {
  const responses = entries.flatMap((entry) =>
    (entry.model ?? []).filter((message) => message.role === "assistant"),
  );
  const why = entries.map(howReadEnded).find((ended) => ended !== undefined);
  return exchangesIn({ entries, docs: {} }).map(({ id, sentAt, answer }) => ({
    event: "answer",
    message: id,
    ms: now - Date.parse(sentAt),
    model: responses.at(-1)?.model ?? model,
    input: sum(responses, ({ usage }) => usage.input + usage.cacheRead + usage.cacheWrite),
    output: sum(responses, ({ usage }) => usage.output),
    calls: responses.length,
    outcome:
      why ??
      (end.kind === "unanswered"
        ? end.reason
        : wordsEnded(answer.state === "answered", responses.at(-1))),
  }));
}

export function refusedLine(message: string, model: string): AnswerLine {
  return {
    event: "answer",
    message,
    ms: 0,
    model,
    input: 0,
    output: 0,
    calls: 0,
    outcome: "dailyLimit",
  };
}

function wordsEnded(
  isAnswered: boolean,
  last: AssistantMessage | undefined,
): "answered" | "outOfRoom" | "empty" {
  if (last?.stopReason === "length") return "outOfRoom";
  return isAnswered ? "answered" : "empty";
}

function sum(responses: AssistantMessage[], count: (response: AssistantMessage) => number): number {
  return responses.reduce((total, response) => total + count(response), 0);
}
