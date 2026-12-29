import { DurableObject } from "cloudflare:workers";
import type { RoomRead, Sent } from "./contract";

const PAGE = 200;
const MOST_PEOPLE = 20;
const MOST_ENTRIES = 20_000;
const MOST_BYTES = 20 * 1024 * 1024;

type Member = {
  person: string;
  state: "invited" | "here" | "left";
  /** What came until then is not for them. Known once they come, and from the invitation on where they see it all. */
  after?: number;
};

/**
 * A talk among any number of people. Its words are sealed with a key that is never here: it knows who is in it, when they
 * wrote, and how much, never what. Whoever is in it may invite someone they are connected with, who reads nothing until
 * they come in.
 */
export class Room extends DurableObject<Env> {
  private readonly sql = this.ctx.storage.sql;

  private get members(): Member[] {
    return this.ctx.storage.kv.get<Member[]>("members") ?? [];
  }
  private member(person: string): Member | undefined {
    return this.members.find((member) => member.person === person);
  }
  private isHere(person: string): boolean {
    return this.member(person)?.state === "here";
  }
  private write(changed: Member): void {
    const { members } = this;
    const index = members.findIndex(({ person }) => person === changed.person);
    // Never moved or taken out: its place is the number the others know a person by.
    this.ctx.storage.kv.put<Member[]>(
      "members",
      index === -1 ? [...members, changed] : members.with(index, changed),
    );
  }
  private get last(): number {
    return this.sql.exec<{ last: number }>("SELECT IFNULL(MAX(seq), 0) AS last FROM entry").one()
      .last;
  }

  /** False when it is someone else's already. */
  make(person: string): boolean {
    if (this.members.length > 0) return this.members[0]?.person === person && this.isHere(person);
    this.sql.exec(
      "CREATE TABLE entry (seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT NOT NULL UNIQUE, person TEXT NOT NULL, at INTEGER NOT NULL, sealed TEXT NOT NULL)",
    );
    this.write({ person, state: "here", after: 0 });
    return true;
  }

  /** What was said before is only shown by the one who said it: with words of anyone else in it, a guest sees it from when they come. */
  invite(
    person: string,
    guest: string,
    seesAll: boolean,
  ): "invited" | "notFound" | "notYours" | "full" {
    if (!this.isHere(person)) return "notFound";
    const known = this.member(guest);
    if (known && known.state !== "left") return "invited";
    if (!known && this.members.length >= MOST_PEOPLE) return "full";
    if (
      seesAll &&
      this.sql.exec("SELECT 1 FROM entry WHERE person <> ? LIMIT 1", person).toArray().length > 0
    )
      return "notYours";
    this.write({ person: guest, state: "invited", ...(seesAll ? { after: 0 } : {}) });
    return "invited";
  }

  come(person: string): boolean {
    const member = this.member(person);
    if (!member || member.state === "left") return false;
    if (member.state === "invited")
      this.write({ person, state: "here", after: member.after ?? this.last });
    return true;
  }

  put(person: string, entries: Sent[]): "put" | "notFound" | "full" {
    if (!this.isHere(person)) return "notFound";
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

  read(person: string, after: number): RoomRead | undefined {
    const member = this.member(person);
    if (member?.state !== "here") return undefined;
    const rows = this.sql
      .exec<{ seq: number; id: string; person: string; at: number; sealed: string }>(
        "SELECT seq, id, person, at, sealed FROM entry WHERE seq > ? ORDER BY seq LIMIT ?",
        Math.max(after, member.after ?? this.last),
        PAGE + 1,
      )
      .toArray();
    const people = this.members.map(({ person: one, state }) => ({ state, isMe: one === person }));
    const numbers = new Map(this.members.map(({ person: one }, number) => [one, number]));
    return {
      people,
      entries: rows
        .slice(0, PAGE)
        .map(({ seq, id, person: by, at, sealed }) => ({
          seq,
          id,
          by: numbers.get(by) ?? -1,
          at: new Date(at).toISOString(),
          sealed,
        })),
      hasMore: rows.length > PAGE,
    };
  }

  /** Also how an invitation is turned down. With nobody left in it, nothing of it is kept. */
  async leave(person: string): Promise<boolean> {
    const member = this.member(person);
    if (!member || member.state === "left") return false;
    this.write({ person, state: "left" });
    if (!this.members.some(({ state }) => state === "here")) await this.ctx.storage.deleteAll();
    return true;
  }
}
