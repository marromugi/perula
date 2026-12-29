import { z } from "@hono/zod-openapi";

const id = (what: string) =>
  z
    .string()
    .regex(/^[0-9a-f]{32}$/)
    .openapi({ description: what });
const sealed = (most: number) =>
  z
    .string()
    .regex(/^[A-Za-z0-9+/]+={0,2}$/)
    .max(most)
    .openapi({ description: "Sealed on an iPhone with a key the server never has, in Base64" });

export const MeetingId = id("Made from the secret in the invitation, which it does not give away");
export const SpaceId = id("Chosen at random by the iPhone that makes the space");
export const PictureId = id("Chosen at random by the iPhone that sends the picture");
export const Note = z.object({ note: sealed(2000) });
export const InviteInput = z
  .object({ id: MeetingId, note: Note.shape.note })
  .openapi("InviteInput");
export const Meeting = z
  .object({
    host: z.string(),
    guest: z.string().optional(),
    opening: z.string().optional(),
    space: z.string().optional(),
    ends: z.iso.datetime(),
  })
  .openapi("Meeting");
export type Meeting = z.infer<typeof Meeting>;
export const AgreeInput = z.object({ space: SpaceId }).openapi("AgreeInput");
export const SpaceInput = z
  .object({
    id: SpaceId,
    like: SpaceId.openapi({ description: "A space with the same people" }),
    isViewing: z
      .boolean()
      .default(false)
      .openapi({
        description: "Only the one who makes it writes, and it is gone once either leaves",
      }),
  })
  .openapi("SpaceInput");
export const Sent = z.object({
  id: id("Chosen at random, so that sending again adds nothing"),
  sealed: sealed(100_000),
});
export type Sent = z.infer<typeof Sent>;
export const EntriesInput = z
  .object({
    entries: z
      .array(Sent)
      .min(1)
      .max(100)
      .openapi({ description: "Together within the 1 MiB of a request" }),
  })
  .openapi("EntriesInput");
export const Entries = z
  .object({
    entries: z.array(
      z.object({
        seq: z.int(),
        id: z.string(),
        isMine: z.boolean(),
        at: z.iso.datetime(),
        sealed: z.string(),
      }),
    ),
    hasMore: z.boolean(),
    isEnded: z.boolean().openapi({ description: "The other person left" }),
  })
  .openapi("Entries");
export type Entries = z.infer<typeof Entries>;

export const RoomId = id("Chosen at random by the iPhone that opens the talk to others");
export const GuestInput = z
  .object({
    seesAll: z
      .boolean()
      .default(false)
      .openapi({ description: "What was said before too, which only who said it all may show" }),
  })
  .openapi("GuestInput");
export const RoomRead = z
  .object({
    people: z
      .array(z.object({ state: z.enum(["invited", "here", "left"]), isMe: z.boolean() }))
      .openapi({ description: "In an order that never changes" }),
    entries: z.array(
      z.object({
        seq: z.int(),
        id: z.string(),
        by: z.int().openapi({ description: "Which of the people, counted from 0" }),
        at: z.iso.datetime(),
        sealed: z.string(),
      }),
    ),
    hasMore: z.boolean(),
  })
  .openapi("RoomRead");
export type RoomRead = z.infer<typeof RoomRead>;
