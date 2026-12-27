import type { AssistantMessage, Message, UserMessage } from "@earendil-works/pi-ai";
import { CalendarRange, READ_CALENDAR } from "./transcript";

const EXCHANGES_SEEN = 20;

/**
 * What the model sees of the conversation: the newest exchanges, with every earlier answer that came from the
 * calendar taken out. An event deleted since then would otherwise come back in a new answer. Words put in the place
 * of such an answer read to the model as its own, and it goes on in their manner, so only a note stays: the question,
 * and the span that was read for it, which says what day the talk was about.
 */
export function withoutOldPlans(messages: readonly Message[]): Message[] {
  const exchanges: Message[][] = [[]];
  for (const message of messages) {
    if (message.role === "user") exchanges.push([message]);
    else exchanges.at(-1)?.push(message);
  }
  const current = exchanges.length - 1;
  return exchanges.flatMap((exchange, index) => {
    if (index === 0 || index === current) return exchange;
    const instructions = exchange.filter((message) => message.role === "system");
    return index > current - EXCHANGES_SEEN
      ? [...instructions, ...settled(exchange)]
      : instructions;
  });
}

function settled(exchange: Message[]): Message[] {
  const question = exchange.filter((message) => message.role === "user");
  const answers = exchange.filter((message) => message.role === "assistant");
  if (!answers.some(isAnswer)) return [];
  if (!answers.some((answer) => answer.content.some((part) => part.type === "toolCall"))) {
    return [...question, ...answers];
  }
  const spans = answers
    .flatMap(spansRead)
    .map(({ from, to }) => `(Answered from the calendar between ${from} and ${to})`);
  return question.map((message) => ({
    ...message,
    content: `<earlier>\n${[wordsOf(message), ...spans].join("\n")}\n</earlier>`,
  }));
}

function spansRead({ content }: AssistantMessage): { from: string; to: string }[] {
  return content.flatMap((part) => {
    if (part.type !== "toolCall" || part.name !== READ_CALENDAR) return [];
    return CalendarRange.safeParse(part.arguments).data ?? [];
  });
}

function wordsOf({ content }: UserMessage): string {
  if (typeof content === "string") return content;
  return content.flatMap((part) => (part.type === "text" ? [part.text] : [])).join("\n\n");
}

/** Words beside a read of the calendar were written before it was read, and answer nothing. */
function isAnswer({ content }: AssistantMessage): boolean {
  const hasText = content.some((part) => part.type === "text" && part.text.trim() !== "");
  return (
    hasText && !content.some((part) => part.type === "toolCall" && part.name === READ_CALENDAR)
  );
}
