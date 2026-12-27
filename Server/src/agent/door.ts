import { DurableObject } from "cloudflare:workers";
import { z } from "@hono/zod-openapi";

const LASTS_MS = 10 * 60 * 1000;

/** Who asks to come in, as the person reads it on their iPhone. */
export const Caller = z
  .object({
    name: z.string().openapi({ description: "What it calls itself" }),
    host: z.string().openapi({ description: "Where the key to what is shown goes" }),
    isVerified: z.boolean().openapi({ description: "The name comes from the site it belongs to" }),
    isLocal: z.boolean().openapi({ description: "An app on the person's own computer" }),
    ends: z.iso.datetime(),
  })
  .openapi("Caller");
export type Caller = z.infer<typeof Caller>;

export const LetInInput = z
  .object({
    space: z.string().regex(/^[0-9a-f]{32}$/),
    note: z
      .string()
      .max(1000)
      .openapi({ description: "The key of the space, sealed with the secret of the code" }),
    canWrite: z.boolean(),
  })
  .openapi("LetInInput");
export type LetIn = { person: string; space: string; note: string; canWrite: boolean };

/** The yes stands from the first claim on. The page hears of it once its space is there, goes on with it, and is done once the agent is in. */
type Kept = { caller: Caller; letIn?: LetIn; step?: "claimed" | "ready" | "going" | "done" };

/** An outside agent waits here for the person's yes. The code on the page holds the secret, which is kept nowhere here. */
export class AgentDoor extends DurableObject<Env> {
  private get kept(): Kept | undefined {
    const kept = this.ctx.storage.kv.get<Kept>("door");
    return kept && Date.parse(kept.caller.ends) > Date.now() ? kept : undefined;
  }
  private keep(kept: Kept): void {
    this.ctx.storage.kv.put<Kept>("door", kept);
  }
  async wait(caller: Omit<Caller, "ends">): Promise<void> {
    const ends = Date.now() + LASTS_MS;
    this.keep({ caller: { ...caller, ends: new Date(ends).toISOString() } });
    await this.ctx.storage.setAlarm(ends);
  }
  caller(): Caller | undefined {
    return this.kept?.letIn ? undefined : this.kept?.caller;
  }

  /** The first yes, or the same one sent again: what it allows can change until the page goes on, and not after. */
  claim(letIn: LetIn): "new" | "again" | "refused" {
    const { kept } = this;
    if (!kept) return "refused";
    if (kept.letIn && (kept.letIn.person !== letIn.person || kept.letIn.space !== letIn.space))
      return "refused";
    if (kept.step === "going" || kept.step === "done")
      return kept.letIn?.canWrite === letIn.canWrite ? "again" : "refused";
    this.keep({ ...kept, letIn, step: kept.step ?? "claimed" });
    return kept.step === "ready" ? "again" : "new";
  }
  /** False when the page was stopped, or the time ran out, since the claim. */
  ready(): boolean {
    const { kept } = this;
    if (kept?.step === "claimed") this.keep({ ...kept, step: "ready" });
    return kept?.step !== undefined;
  }
  /** The space it named was not theirs to use. */
  unclaim(): void {
    const { kept } = this;
    if (kept?.step === "claimed") this.keep({ caller: kept.caller });
  }

  /** What the page is told while it waits. */
  look(): "waiting" | "ready" | "over" {
    const { kept } = this;
    if (!kept || kept.step === "done") return "over";
    return kept.step === "ready" ? "ready" : "waiting";
  }
  /** The page goes on with the yes, which can't change from here on. Only the first request to ask gets it. */
  take(): LetIn | "taken" | undefined {
    const { kept } = this;
    if (kept?.step === "going" || kept?.step === "done") return "taken";
    if (kept?.step !== "ready") return undefined;
    this.keep({ ...kept, step: "going" });
    return kept.letIn;
  }
  /** The page couldn't go on after all. */
  giveBack(): void {
    const { kept } = this;
    if (kept?.step === "going") this.keep({ ...kept, step: "ready" });
  }
  /** The agent is in. The yes stays until the time is over, for an iPhone that didn't hear it was taken. */
  done(): void {
    const { kept } = this;
    if (kept?.step === "going")
      this.keep({ ...kept, letIn: kept.letIn && { ...kept.letIn, note: "" }, step: "done" });
  }
  /** Nobody comes in, and a space made for them goes. */
  async close(): Promise<void> {
    const kept = this.ctx.storage.kv.get<Kept>("door");
    if (kept?.letIn && (kept.step === "ready" || kept.step === "going"))
      await this.ctx.exports.SharedSpace.getByName(kept.letIn.space).leave(kept.letIn.person);
    await this.ctx.storage.deleteAll();
  }
  async alarm(): Promise<void> {
    await this.close();
  }
}
