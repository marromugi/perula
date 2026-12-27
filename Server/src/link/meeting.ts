import { DurableObject } from "cloudflare:workers";
import type { Meeting } from "./contract";

const LASTS_MS = 10 * 60 * 1000;

type Kept = {
  host: string;
  hostNote: string;
  guest?: { person: string; note: string };
  opening?: string;
  space?: { id: string; isMade: boolean };
  ends: number;
};

/** Where two people meet once. The notes they leave are sealed on their iPhones. */
export class MeetingPlace extends DurableObject<Env> {
  private get kept(): Kept | undefined {
    const kept = this.ctx.storage.kv.get<Kept>("meeting");
    // The alarm may come late.
    return kept && kept.ends > Date.now() ? kept : undefined;
  }
  private keep(meeting: Kept): void {
    this.ctx.storage.kv.put("meeting", meeting);
  }

  /** False when someone else's invitation, or another one, was there before. */
  async invite(host: string, note: string): Promise<boolean> {
    if (this.ctx.storage.kv.get("meeting") !== undefined)
      return this.kept?.host === host && this.kept.hostNote === note;
    const ends = Date.now() + LASTS_MS;
    this.keep({ host, hostNote: note, ends });
    await this.ctx.storage.setAlarm(ends);
    return true;
  }

  /** The invitation, for anyone who has its id until a guest came. After that, only for the two. */
  see(person: string): Meeting | undefined {
    const { kept } = this;
    if (!kept || (kept.guest && person !== kept.host && person !== kept.guest.person))
      return undefined;
    return {
      host: kept.hostNote,
      guest: kept.guest?.note,
      opening: kept.opening,
      space: kept.space?.isMade ? kept.space.id : undefined,
      ends: new Date(kept.ends).toISOString(),
    };
  }

  /** The first to come is the guest, and nobody after. */
  come(person: string, note: string): "came" | "taken" | "notFound" {
    const { kept } = this;
    if (!kept) return "notFound";
    if (kept.host === person) return "taken";
    if (kept.guest)
      return kept.guest.person === person && kept.guest.note === note ? "came" : "taken";
    this.keep({ ...kept, guest: { person, note } });
    return "came";
  }

  open(person: string, opening: string): boolean {
    const { kept } = this;
    if (!kept?.guest || kept.host !== person || (kept.opening ?? opening) !== opening) return false;
    this.keep({ ...kept, opening });
    return true;
  }

  /**
   * The host's yes to one space, and who is to have it. Nobody is told of it until it is made. The meeting then lasts as
   * long again, so that the guest hears of it.
   */
  async agree(
    person: string,
    space: string,
  ): Promise<{ people: string[]; isMade: boolean } | undefined> {
    const { kept } = this;
    if (
      !kept?.guest ||
      kept.host !== person ||
      kept.opening === undefined ||
      (kept.space && kept.space.id !== space)
    )
      return undefined;
    if (!kept.space) {
      const ends = Date.now() + LASTS_MS;
      this.keep({ ...kept, space: { id: space, isMade: false }, ends });
      await this.ctx.storage.setAlarm(ends);
    }
    return { people: [kept.host, kept.guest.person], isMade: kept.space?.isMade ?? false };
  }
  /** Tells the guest of the space, unless the meeting ended meanwhile. */
  made(space: string): void {
    const { kept } = this;
    if (kept?.space?.id === space) this.keep({ ...kept, space: { id: space, isMade: true } });
  }
  /** Lets the host choose another space, when others have this one. */
  refuse(space: string): void {
    const { kept } = this;
    if (kept?.space?.id === space && !kept.space.isMade) this.keep({ ...kept, space: undefined });
  }

  async end(person: string): Promise<boolean> {
    const { kept } = this;
    if (!kept || (kept.host !== person && kept.guest?.person !== person)) return false;
    await this.ctx.storage.deleteAll();
    return true;
  }

  async alarm(): Promise<void> {
    await this.ctx.storage.deleteAll();
  }
}
