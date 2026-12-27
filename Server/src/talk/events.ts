import type { Told } from "../contract";

/** Each step as a Server-Sent Event. Tells the talk to stop once nobody listens. */
export function eventsOf(
  talk: (signal: AbortSignal) => AsyncGenerator<Told>,
): ReadableStream<Uint8Array> {
  const leaving = new AbortController();
  const steps = talk(leaving.signal);
  const encoder = new TextEncoder();
  return new ReadableStream({
    async pull(controller) {
      try {
        const { done, value } = await steps.next();
        if (done) controller.close();
        else controller.enqueue(encoder.encode(`data: ${JSON.stringify(value)}\n\n`));
      } catch (error) {
        if (leaving.signal.aborted) return;
        // The words may be in the message, so only the kind of error goes on from here.
        console.error(
          JSON.stringify({
            event: "talk_broke",
            error: error instanceof Error ? error.name : typeof error,
          }),
        );
        controller.error(new Error("The talk broke"));
      }
    },
    cancel() {
      leaving.abort();
    },
  });
}
