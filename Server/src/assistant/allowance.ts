import { daysIn } from "../clock";
import { MOST_STEPS } from "../contract";

const DAY_MS = 24 * 60 * 60 * 1000;
/** How long the time of a message counts. A day can last 25 hours, where the clocks go back. */
export const COUNTED_MS = 2 * DAY_MS;

/** The first step, those after it, and a few that broke off on the way. */
const MOST_TRIES = MOST_STEPS + 4;

/** Counts the messages a person sends in a day. Each message id counts once, however often it is sent. */
export class Allowance {
  constructor(
    private readonly sql: SqlStorage,
    private readonly limit: number,
  ) {
    if (!Number.isInteger(limit) || limit < 0)
      throw new Error("DAILY_LIMIT must be a whole number, 0 or more");
    this.createTables();
  }

  /** False when the message is new and the day's messages are used up. */
  take(messageId: string, timeZone: string, now = new Date()): boolean {
    if (this.sql.exec("SELECT 1 FROM asked WHERE id = ?", messageId).toArray().length > 0)
      return true;
    const sent = this.spent();
    const dayOf = daysIn(timeZone);
    const sentToday = sent.filter((at) => dayOf(new Date(at)) === dayOf(now));
    // 24 hours in one time zone reach into two days, so this stops those who keep naming other zones.
    const sentLately = sent.filter((at) => at > now.getTime() - DAY_MS);
    if (sentToday.length >= this.limit || sentLately.length >= 2 * this.limit) return false;
    this.forget(now);
    this.sql.exec("INSERT INTO sent (at) VALUES (?)", now.getTime());
    this.sql.exec("INSERT INTO asked (id) VALUES (?)", messageId);
    return true;
  }

  /** False as well when the message has taken all of its steps, or more would be free for one who sends them for ever. */
  step(messageId: string, timeZone: string, now = new Date()): boolean {
    // Apart from the messages, or an id paid for as one would be good for the other as well.
    if (!this.take(`turn ${messageId}`, timeZone, now)) return false;
    const { taken } = this.sql
      .exec<{ taken: number }>(
        "INSERT INTO steps (id, taken) VALUES (?, 1) ON CONFLICT (id) DO UPDATE SET taken = taken + 1 RETURNING taken",
        messageId,
      )
      .one();
    return taken <= MOST_TRIES;
  }

  /** When each message that has not been forgotten was sent, in milliseconds. */
  spent(): number[] {
    return this.sql
      .exec<{ at: number }>("SELECT at FROM sent")
      .toArray()
      .map(({ at }) => at);
  }

  /** Puts back what was spent, after everything else the object stored was deleted. */
  restore(spent: readonly number[]): void {
    this.createTables();
    for (const at of spent) this.sql.exec("INSERT INTO sent (at) VALUES (?)", at);
  }

  forget(now: Date): void {
    this.sql.exec("DELETE FROM sent WHERE at <= ?", now.getTime() - COUNTED_MS);
  }

  private createTables(): void {
    this.sql.exec("CREATE TABLE IF NOT EXISTS sent (at INTEGER NOT NULL)");
    this.sql.exec("CREATE TABLE IF NOT EXISTS asked (id TEXT PRIMARY KEY) WITHOUT ROWID");
    this.sql.exec(
      "CREATE TABLE IF NOT EXISTS steps (id TEXT PRIMARY KEY, taken INTEGER NOT NULL) WITHOUT ROWID",
    );
  }
}
