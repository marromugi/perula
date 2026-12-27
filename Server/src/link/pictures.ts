import { DurableObject } from "cloudflare:workers";
import { Turns } from "./turns";

/** Around a thousand pictures of one person. */
const MOST_BYTES = 300 * 1024 * 1024;
/** How long a picture waits to be shown to someone. */
const UNLENT_MS = 24 * 60 * 60 * 1000;
/** When what could not be deleted is tried again. */
const AGAIN_MS = 60 * 1000;
/** As many as R2 deletes at once. */
const BATCH = 1000;

/** Coming until R2 has it, and going until R2 has let go of it. Only what is here is lent. */
type State = "coming" | "here" | "going";

/**
 * The pictures one person shows to others, each kept once in R2, sealed with a key that is never here. It knows which spaces
 * each is lent to, and deletes it as soon as there is none.
 */
export class PictureShelf extends DurableObject<Env> {
  private readonly sql = this.ctx.storage.sql;
  /** One at a time, or a late write could bring back what was deleted since. */
  private readonly r2 = new Turns();

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    this.sql.exec(
      "CREATE TABLE IF NOT EXISTS picture (id TEXT PRIMARY KEY, size INTEGER NOT NULL, at INTEGER NOT NULL, state TEXT NOT NULL)",
    );
    this.sql.exec(
      "CREATE TABLE IF NOT EXISTS loan (picture TEXT NOT NULL, space TEXT NOT NULL, PRIMARY KEY (picture, space))",
    );
  }

  /** No other person's shelf has the same place, whatever id they choose. */
  private placeOf(id: string): string {
    return `${this.ctx.id.toString()}/${id}`;
  }
  private stateOf(id: string): State | undefined {
    return this.sql
      .exec<{ state: State }>("SELECT state FROM picture WHERE id = ?", id)
      .toArray()[0]?.state;
  }

  /** Sent again after an answer that did not arrive, it stays as it was, for another day. */
  put(id: string, sealed: ArrayBuffer): Promise<"put" | "taken" | "full"> {
    return this.r2.take(async () => {
      const state = this.stateOf(id);
      if (state === "going") return "taken";
      if (state === "here") {
        this.sql.exec("UPDATE picture SET at = ? WHERE id = ?", Date.now(), id);
        return "put";
      }
      const { used } = this.sql
        .exec<{ used: number }>(
          "SELECT COALESCE(SUM(size), 0) AS used FROM picture WHERE id != ?",
          id,
        )
        .one();
      if (used + sealed.byteLength > MOST_BYTES) return "full";
      this.sql.exec(
        "INSERT OR REPLACE INTO picture (id, size, at, state) VALUES (?, ?, ?, 'coming')",
        id,
        sealed.byteLength,
        Date.now(),
      );
      await this.wakeBy(Date.now() + UNLENT_MS);
      await this.env.PICTURES.put(this.placeOf(id), sealed);
      this.sql.exec("UPDATE picture SET state = 'here' WHERE id = ? AND state = 'coming'", id);
      return "put";
    });
  }

  /** Where it is in R2, for a space to find it by. Nothing when it isn't here. */
  lend(id: string, space: string): string | undefined {
    if (this.stateOf(id) !== "here") return undefined;
    this.sql.exec("INSERT OR IGNORE INTO loan (picture, space) VALUES (?, ?)", id, space);
    return this.placeOf(id);
  }

  /** Without ids, all that was lent to the space. */
  async takeBack(space: string, ids?: string[]): Promise<void> {
    const back =
      ids ??
      this.sql
        .exec<{ picture: string }>("SELECT picture FROM loan WHERE space = ?", space)
        .toArray()
        .map(({ picture }) => picture);
    for (const id of back)
      this.sql.exec("DELETE FROM loan WHERE picture = ? AND space = ?", id, space);
    const gone = back.filter(
      (id) => this.sql.exec("SELECT 1 FROM loan WHERE picture = ?", id).toArray().length === 0,
    );
    await this.mark(gone);
    // Nobody can fetch them any more, so nobody waits for R2.
    this.ctx.waitUntil(this.letGo());
  }

  /** Marked first, so that whatever fails midway is deleted later all the same. */
  private async mark(ids: string[]): Promise<void> {
    if (ids.length === 0) return;
    for (const id of ids) this.sql.exec("UPDATE picture SET state = 'going' WHERE id = ?", id);
    await this.wakeBy(Date.now() + AGAIN_MS);
  }
  /** Looks for what is marked when its turn comes: one may have been deleted, and sent again since. */
  private letGo(): Promise<void> {
    return this.r2.take(async () => {
      const going = this.sql
        .exec<{ id: string }>("SELECT id FROM picture WHERE state = 'going'")
        .toArray()
        .map(({ id }) => id);
      for (let from = 0; from < going.length; from += BATCH) {
        const batch = going.slice(from, from + BATCH);
        try {
          await this.env.PICTURES.delete(batch.map((id) => this.placeOf(id)));
        } catch (error) {
          const kind = error instanceof Error ? error.name : "unknown";
          console.error(JSON.stringify({ event: "pictures_not_deleted", error: kind }));
          return;
        }
        for (const id of batch) this.sql.exec("DELETE FROM picture WHERE id = ?", id);
      }
    });
  }

  private async wakeBy(time: number): Promise<void> {
    const next = await this.ctx.storage.getAlarm();
    if (next === null || next > time) await this.ctx.storage.setAlarm(time);
  }

  /** Deletes what nobody was shown in time, and what should have been gone by now. */
  async alarm(): Promise<void> {
    const over = this.sql
      .exec<{ id: string }>(
        "SELECT id FROM picture WHERE state = 'going' OR (at <= ? AND id NOT IN (SELECT picture FROM loan))",
        Date.now() - UNLENT_MS,
      )
      .toArray()
      .map(({ id }) => id);
    await this.mark(over);
    await this.letGo();
    const { next } = this.sql
      .exec<{ next: number | null }>(
        "SELECT MIN(at) AS next FROM picture WHERE state != 'going' AND id NOT IN (SELECT picture FROM loan)",
      )
      .one();
    if (next !== null) await this.wakeBy(next + UNLENT_MS);
  }
}
