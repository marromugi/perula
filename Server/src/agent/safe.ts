import { DurableObject } from "cloudflare:workers";

type Kept = { text: string; ends?: number };

/**
 * What the way in keeps of one agent: its grant and tokens as hashes, and what they open sealed with the token itself.
 * Other things of the way in, such as a page waiting for its answer, have one each.
 */
export class AgentSafe extends DurableObject<Env> {
  read(key: string): string | null {
    const kept = this.ctx.storage.kv.get<Kept>(key);
    return kept && !isOver(kept) ? kept.text : null;
  }
  names(prefix: string): string[] {
    return [...this.ctx.storage.kv.list<Kept>({ prefix })].flatMap(([key, kept]) =>
      isOver(kept) ? [] : [key],
    );
  }
  async write(key: string, text: string, ends?: number): Promise<void> {
    this.ctx.storage.kv.put<Kept>(key, { text, ends });
    await this.tidy();
  }
  async remove(key: string): Promise<void> {
    this.ctx.storage.kv.delete(key);
    await this.tidy();
  }
  async forget(): Promise<void> {
    await this.ctx.storage.deleteAll();
  }
  async alarm(): Promise<void> {
    await this.tidy();
  }
  /** Lets go of what is over, and wakes for the next. */
  private async tidy(): Promise<void> {
    const all = [...this.ctx.storage.kv.list<Kept>()];
    for (const [key, kept] of all) if (isOver(kept)) this.ctx.storage.kv.delete(key);
    const left = all.filter(([, kept]) => !isOver(kept));
    if (left.length === 0) return this.ctx.storage.deleteAll();
    const next = Math.min(...left.map(([, kept]) => kept.ends ?? Infinity));
    if (Number.isFinite(next)) await this.ctx.storage.setAlarm(next);
  }
}
const isOver = ({ ends }: Kept) => ends !== undefined && ends <= Date.now();

/** Everything of one agent is in one place, by the agent's id, which is the second part of `grant:` and `token:` names. */
const placeOf = (key: string) => /^(?:grant|token):([^:]+):/.exec(key)?.[1] ?? key;

/** Stands where the OAuth library looks for a KV namespace, with only what it uses of one. */
export function safeAsKv(safes: Cloudflare.Exports["AgentSafe"]): KVNamespace {
  const at = (key: string) => safes.getByName(placeOf(key));
  const kv = {
    async get(key: string, options?: { type?: string }): Promise<unknown> {
      const text = await at(key).read(key);
      return text !== null && options?.type === "json" ? (JSON.parse(text) as unknown) : text;
    },
    async put(
      key: string,
      text: string,
      { expiration, expirationTtl }: KVNamespacePutOptions = {},
    ): Promise<void> {
      const ends = expiration
        ? expiration * 1000
        : expirationTtl
          ? Date.now() + expirationTtl * 1000
          : undefined;
      await at(key).write(key, text, ends);
    },
    async delete(key: string): Promise<void> {
      await at(key).remove(key);
    },
    async list({ prefix }: { prefix: string }) {
      return {
        keys: (await at(prefix).names(prefix)).map((name) => ({ name })),
        list_complete: true,
      };
    },
  };
  return kv as unknown as KVNamespace;
}
