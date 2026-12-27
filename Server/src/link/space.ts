import { DurableObject } from "cloudflare:workers";
import type { Entries, Sent } from "./contract";
import { Turns } from "./turns";

/** How long what was shared can still be read by the one who stayed. */
const ENDED_MS = 30 * 24 * 60 * 60 * 1000;
/** When pictures that could not be given back are tried again. */
const AGAIN_MS = 60 * 1000;
const PAGE = 200;
/** More than two people gather for years. */
const MOST_ENTRIES = 20_000;
const MOST_BYTES = 20 * 1024 * 1024;

type Member = { person: string; hasLeft: boolean };

/**
 * What two people share, or a person and an outside agent. Each entry is sealed with a key that is never here: it knows who,
 * when, and how much, never what. The key is on the people's iPhones, and inside the agent's token.
 *
 * Where one only shows the other, it has a writer, and closes once either leaves: who is no longer shown it has the key still.
 * Nothing of it is kept but that it closed, or either could make it again under its id, with themself as the writer.
 */
export class SharedSpace extends DurableObject<Env> {
  private readonly sql = this.ctx.storage.sql;

  /** Nobody, for a space that isn't there. Asked first, so that asking leaves nothing behind. */
  private get members(): Member[] {
    return this.ctx.storage.kv.get<Member[]>("members") ?? [];
  }
  private isMember(person: string): boolean {
    return this.members.some((member) => member.person === person && !member.hasLeft);
  }
  private get isEnded(): boolean {
    return this.members.some((member) => member.hasLeft);
  }

  /** Why this person may put nothing here. */
  private refusal(person: string): "notFound" | "viewOnly" | "ended" | undefined {
    if (!this.isMember(person)) return "notFound";
    if (this.writer !== undefined && this.writer !== person) return "viewOnly";
    return this.isEnded ? "ended" : undefined;
  }

  /** The only one who may write, where there is one. */
  private get writer(): string | undefined {
    return this.ctx.storage.kv.get<string>("writer");
  }

  private get isForAgent(): boolean {
    return this.members.some(({ person }) => person.startsWith("agent:"));
  }
  /** What the shelves know this space by. */
  private get name(): string {
    return this.ctx.id.toString();
  }

  /** False when it is there already, for others, with another writer, or for no longer both. With a pass, it is where the person leaves word for that agent. */
  found(people: string[], { pass, writer }: { pass?: string; writer?: string } = {}): boolean {
    if (this.ctx.storage.kv.get("closed")) return false;
    const { members } = this;
    if (members.length > 0)
      return (
        !this.isEnded &&
        this.writer === writer &&
        members.map(({ person }) => person).join("\n") === people.toSorted().join("\n")
      );
    this.sql.exec(
      "CREATE TABLE entry (seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT NOT NULL UNIQUE, person TEXT NOT NULL, at INTEGER NOT NULL, sealed TEXT NOT NULL)",
    );
    this.ctx.storage.kv.put<Member[]>(
      "members",
      people.toSorted().map((person) => ({ person, hasLeft: false })),
    );
    if (pass) this.ctx.storage.kv.put("pass", pass);
    if (writer) this.ctx.storage.kv.put("writer", writer);
    return true;
  }

  /** The people of this space, for another one with the same people. */
  people(person: string): string[] | undefined {
    return this.isMember(person) && !this.isEnded
      ? this.members.map((member) => member.person)
      : undefined;
  }

  put(person: string, entries: Sent[]): "put" | "notFound" | "viewOnly" | "ended" | "full" {
    const refused = this.refusal(person);
    if (refused) return refused;
    // Sent again after an answer that did not arrive, an entry stays where it was and takes no room.
    const fresh = entries.filter(
      ({ id }, index) =>
        entries.findIndex((entry) => entry.id === id) === index &&
        this.sql.exec("SELECT 1 FROM entry WHERE id = ?", id).toArray().length === 0,
    );
    if (fresh.length === 0) return "put";
    const { count } = this.sql.exec<{ count: number }>("SELECT COUNT(*) AS count FROM entry").one();
    if (count + fresh.length > MOST_ENTRIES || this.sql.databaseSize > MOST_BYTES) return "full";
    for (const { id, sealed } of fresh)
      this.sql.exec(
        "INSERT INTO entry (id, person, at, sealed) VALUES (?, ?, ?, ?)",
        id,
        person,
        Date.now(),
        sealed,
      );
    return "put";
  }

  read(person: string, after: number): Entries | undefined {
    if (!this.isMember(person)) return undefined;
    const rows = this.sql
      .exec<{ seq: number; id: string; person: string; at: number; sealed: string }>(
        "SELECT seq, id, person, at, sealed FROM entry WHERE seq > ? ORDER BY seq LIMIT ?",
        after,
        PAGE + 1,
      )
      .toArray();
    const entries = rows
      .slice(0, PAGE)
      .map(({ seq, id, person: by, at, sealed }) => ({
        seq,
        id,
        isMine: by === person,
        at: new Date(at).toISOString(),
        sealed,
      }));
    return { entries, hasMore: rows.length > PAGE, isEnded: this.isEnded };
  }

  // Pictures, each on the shelf of whoever put it in. What the shelf was asked to lend always has a row here, written before
  // it is asked and deleted after it has it back. A row without a place is shown to nobody.
  private readonly lending = new Turns();

  /** A space made before there were any has no table for them. */
  private pictures(): { id: string; person: string; place: string | null }[] {
    this.sql.exec(
      "CREATE TABLE IF NOT EXISTS picture (id TEXT PRIMARY KEY, person TEXT NOT NULL, place TEXT)",
    );
    return this.sql
      .exec<{ id: string; person: string; place: string | null }>(
        "SELECT id, person, place FROM picture",
      )
      .toArray();
  }
  private shelfOf(person: string) {
    return this.ctx.exports.PictureShelf.getByName(person);
  }

  /** Lets the others see a picture of the person's. An outside agent is shown none. */
  lend(
    person: string,
    id: string,
  ): Promise<"lent" | "notFound" | "viewOnly" | "ended" | "noPicture"> {
    return this.lending.take(async () => {
      const refused = this.isForAgent ? "notFound" : this.refusal(person);
      if (refused) return refused;
      if (this.pictures().some((picture) => picture.id === id && picture.person !== person))
        return "noPicture";
      this.sql.exec("INSERT OR IGNORE INTO picture (id, person) VALUES (?, ?)", id, person);
      const place = await this.shelfOf(person).lend(id, this.name);
      if (place === undefined) {
        this.sql.exec("DELETE FROM picture WHERE id = ?", id);
        return "noPicture";
      }
      this.sql.exec("UPDATE picture SET place = ? WHERE id = ?", place, id);
      return "lent";
    });
  }
  /** Whoever may write may also take away what the other put in, as with everything else here. */
  takeBack(person: string, id: string): Promise<"done" | "notFound" | "viewOnly" | "ended"> {
    return this.lending.take(async () => {
      const refused = this.refusal(person);
      if (refused) return refused;
      const picture = this.pictures().find((one) => one.id === id);
      if (picture) {
        this.sql.exec("UPDATE picture SET place = NULL WHERE id = ?", id);
        await this.shelfOf(picture.person).takeBack(this.name, [id]);
        this.sql.exec("DELETE FROM picture WHERE id = ?", id);
      }
      return "done";
    });
  }
  /** Where a picture is, for those who are here now. */
  find(person: string, id: string): string | undefined {
    if (!this.isMember(person)) return undefined;
    return this.pictures().find((picture) => picture.id === id)?.place ?? undefined;
  }
  /** For a space that is over, whose rows go with it. */
  private async returnPictures(): Promise<void> {
    const people = [...new Set(this.pictures().map(({ person }) => person))];
    this.sql.exec("UPDATE picture SET place = NULL");
    await Promise.all(people.map((person) => this.shelfOf(person).takeBack(this.name)));
  }

  /**
   * Nothing new comes to the one who stays, who can still read what came before, pictures too. Once it is there for nobody,
   * the pictures go first, so that whoever leaves can ask again when that failed.
   */
  async leave(person: string): Promise<boolean> {
    if (!this.isMember(person)) return false;
    return this.lending.take(async () => {
      // Left by a second request meanwhile, there is nothing left to leave.
      if (!this.isMember(person)) return true;
      if (this.writer !== undefined) {
        await this.returnPictures();
        for (const table of ["entry", "picture"]) this.sql.exec(`DROP TABLE ${table}`);
        for (const key of ["members", "writer"]) this.ctx.storage.kv.delete(key);
        this.ctx.storage.kv.put("closed", true);
        return true;
      }
      const members = this.members.map((member) =>
        member.person === person ? { person, hasLeft: true } : member,
      );
      // An outside agent keeps nothing of what the person no longer shows it.
      if (members.every((member) => member.hasLeft || member.person.startsWith("agent:"))) {
        await this.returnPictures();
        const pass = this.ctx.storage.kv.get<string>("pass");
        if (pass) await this.ctx.exports.AgentSafe.getByName(pass).forget();
        await this.ctx.storage.deleteAll();
        return true;
      }
      this.ctx.storage.kv.put("members", members);
      await this.ctx.storage.setAlarm(Date.now() + ENDED_MS);
      return true;
    });
  }

  async alarm(): Promise<void> {
    await this.lending.take(async () => {
      try {
        await this.returnPictures();
      } catch (error) {
        const kind = error instanceof Error ? error.name : "unknown";
        console.error(JSON.stringify({ event: "pictures_not_returned", error: kind }));
        await this.ctx.storage.setAlarm(Date.now() + AGAIN_MS);
        return;
      }
      await this.ctx.storage.deleteAll();
    });
  }
}
