import { z } from "@hono/zod-openapi";

// What the iPhone and the server agree on. openapi.json is written from here and the routes in index.ts with `pnpm openapi`, and the iPhone's code from that.

const Moment = z.iso.datetime({ offset: true });

export const SignInInput = z
  .object({
    identityToken: z
      .string()
      .min(1)
      .max(8000)
      .openapi({ description: "The identity token from Sign in with Apple" }),
    nonce: z
      .string()
      .min(16)
      .max(200)
      .openapi({ description: "The value whose SHA-256, in hex, was given to Apple" }),
  })
  .openapi("SignInInput");

export const SignedIn = z.object({ token: z.string() }).openapi("SignedIn");

export const MessageId = z.uuid().openapi("MessageId");

export const MessageInput = z
  .object({
    id: MessageId.openapi({
      description:
        "Sending the same id again returns the same answer, while the conversation still shows it",
    }),
    text: z.string().trim().min(1).max(2000),
    timeZone: z
      .string()
      .max(100)
      .refine(isTimeZone, "unknown time zone")
      .openapi({ example: "Asia/Tokyo" }),
  })
  .openapi("MessageInput");
export type MessageInput = z.infer<typeof MessageInput>;

export const CalendarEvent = z
  .object({ title: z.string().max(500), start: Moment, end: Moment, isAllDay: z.boolean() })
  .openapi("CalendarEvent");
export type CalendarEvent = z.infer<typeof CalendarEvent>;

export const PhoneRequest = z
  .object({ id: z.string().regex(/^\d{1,15}$/), from: Moment, to: Moment })
  .openapi("PhoneRequest", {
    description: "Asks the iPhone for every calendar event between two moments",
  });
export type PhoneRequest = z.infer<typeof PhoneRequest>;

export const PhoneReply = z
  .object({
    access: z.enum(["granted", "denied"]),
    events: z.array(CalendarEvent).max(200),
    isComplete: z.boolean().openapi({ description: "False when there were more events than fit" }),
  })
  .openapi("PhoneReply");
export type PhoneReply = z.infer<typeof PhoneReply>;

export const AnswerState = z
  .enum(["working", "waitingForPhone", "answered", "calendarDenied", "unanswered"])
  .openapi("AnswerState", {
    description: "phoneRequest is present while waitingForPhone, and only then",
  });

export const Answer = z
  .object({
    state: AnswerState,
    text: z.string(),
    events: z.array(CalendarEvent).openapi({ description: "The events the answer is about" }),
    phoneRequest: PhoneRequest.optional(),
  })
  .openapi("Answer", {
    description: "All of the answer so far. A stream sends it again each time it grows.",
  });
export type Answer = z.infer<typeof Answer>;

export const Exchange = z
  .object({
    id: MessageId,
    author: z
      .enum(["person", "outside"])
      .openapi({
        description: "outside: a webhook, a timer, or word from the phone, not the person",
      }),
    text: z.string(),
    sentAt: Moment,
    answer: Answer,
  })
  .openapi("Exchange");
export type Exchange = z.infer<typeof Exchange>;

export const Conversation = z
  .object({
    exchanges: z
      .array(Exchange)
      .openapi({ description: "Oldest first; only the newest are kept in view" }),
  })
  .openapi("Conversation");

export const SharedInput = z
  .object({
    timeZone: MessageInput.shape.timeZone,
    language: z.enum(["en", "ja"]).openapi({ description: "What the summary is written in" }),
    link: z.string().max(2000).optional(),
    title: z.string().max(1000).optional(),
    text: z.string().max(10_000).optional().openapi({ description: "What the page or post says" }),
    wordsInPicture: z
      .string()
      .max(10_000)
      .optional()
      .openapi({ description: "Read on the iPhone. The picture itself is never sent." }),
    note: z.string().max(500).optional().openapi({ description: "What the person added" }),
  })
  .refine(
    ({ link, title, text, wordsInPicture, note }) =>
      [link, title, text, wordsInPicture, note].some((words) => words?.trim()),
    { error: "nothing was shared" },
  )
  .openapi("SharedInput");
export type SharedInput = z.infer<typeof SharedInput>;

const Day = z.string().regex(/^\d{4}-\d\d-\d\d(T([01]\d|2[0-3]):[0-5]\d)?$/);

export const SharedPlace = z
  .object({
    name: z.string(),
    area: z
      .string()
      .nullable()
      .openapi({ description: "A station, district, city, or address, as far as it was written" }),
  })
  .openapi("SharedPlace");

export const SharedReading = z
  .object({
    kind: z.enum(["place", "event", "product", "article", "other"]),
    name: z
      .string()
      .nullable()
      .openapi({ description: "What it is called, or null when it doesn't say" }),
    summary: z.string().nullable().openapi({ description: "What it is, in a few words" }),
    places: z
      .array(SharedPlace)
      .openapi({ description: "Every place it is about, or none when no name is written" }),
    starts: Day.nullable().openapi({
      description:
        "The day an event starts, like 2026-12-24, with the time after it, like 2026-12-24T18:00, when it is written",
    }),
    ends: Day.nullable(),
    hours: z
      .string()
      .nullable()
      .openapi({ description: "Opening hours, only as they were written" }),
  })
  .openapi("SharedReading", {
    description:
      "What was found in what was shared. Nothing in it is guessed but the year of a day written without one.",
  });
export type SharedReading = z.infer<typeof SharedReading>;

export const FieldType = z
  .enum(["text", "number", "money", "moment", "place", "person"])
  .openapi("FieldType", {
    description: "Pictures are not among them: they never come from the server",
  });
export type FieldType = z.infer<typeof FieldType>;

const Name = z.string().trim().min(1).max(60);

export const NotebookField = z.object({ name: Name, type: FieldType }).openapi("NotebookField");
export type NotebookField = z.infer<typeof NotebookField>;

export const Template = z
  .enum(["money"])
  .openapi("Template", { description: "A notebook whose name and fields are always the same" });

export const Notebook = z
  .object({
    name: Name,
    template: Template.optional(),
    fields: z.array(NotebookField).min(1).max(20),
  })
  .openapi("Notebook", {
    description: "What a notebook keeps. What is written in it is never sent.",
  });
export type Notebook = z.infer<typeof Notebook>;

export const NotebookInput = z
  .object({
    timeZone: MessageInput.shape.timeZone,
    language: SharedInput.shape.language,
    request: z
      .string()
      .trim()
      .max(1000)
      .optional()
      .openapi({ description: "What the person asked for" }),
    wordsInPicture: z
      .string()
      .max(10_000)
      .optional()
      .openapi({ description: "Read on the iPhone, with long numbers hidden" }),
    picture: z
      .base64()
      .max(480_000)
      .optional()
      .openapi({ description: "A JPEG, sent only when its words are not enough" }),
    notebooks: z
      .array(Notebook)
      .max(50)
      .openapi({ description: "Those the person has. No two have the same name." }),
    declined: z.array(Name).max(50).openapi({ description: "Notebooks the person did not want" }),
  })
  .refine(
    ({ request, wordsInPicture, picture }) =>
      [request, wordsInPicture, picture].some((given) => given?.trim()),
    { error: "nothing was asked" },
  )
  .openapi("NotebookInput");
export type NotebookInput = z.infer<typeof NotebookInput>;

export const NotebookValue = z
  .object({
    field: Name,
    value: z
      .string()
      .min(1)
      .max(500)
      .openapi({
        description:
          "money is like 2480 JPY, a moment like 2026-12-24 or 2026-12-24T18:00, and a number like 12.5",
      }),
    source: z
      .enum(["written", "said", "guessed"])
      .openapi({ description: "written: in the picture. said: by the person." }),
  })
  .openapi("NotebookValue");
export type NotebookValue = z.infer<typeof NotebookValue>;

export const PaidItem = z
  .object({
    name: Name,
    amount: z
      .string()
      .max(40)
      .openapi({
        description: "What was paid for this line after its own discount, like 1280 JPY",
      }),
  })
  .openapi("PaidItem");
export type PaidItem = z.infer<typeof PaidItem>;

export const NotebookReading = z
  .object({
    does: z
      .enum(["write", "propose", "open", "answer", "ask"])
      .openapi({
        description:
          "write: one entry for the notebook, which the person has. propose: a notebook they don't have, with its first entry. open: what they ask is in the notebook. answer and ask: words only. The first three come with the notebook. A write without values means that none could be read.",
      }),
    notebook: Notebook.optional(),
    values: z.array(NotebookValue),
    items: z
      .array(PaidItem)
      .max(60)
      .optional()
      .openapi({
        description:
          "The lines of a receipt, only with the money template, and only when any could be read and there are no more than 60. They may not add up to the total.",
      }),
    words: z
      .string()
      .optional()
      .openapi({
        description:
          "Always there for answer. An ask without them leaves the asking to the iPhone.",
      }),
  })
  .openapi("NotebookReading");
export type NotebookReading = z.infer<typeof NotebookReading>;

const ThingId = z
  .string()
  .regex(/^[1-9]\d{0,2}$/)
  .openapi("ThingId", {
    description: "Given by the iPhone, and the same thing's for as long as they talk",
  });

export const Thing = z
  .object({
    id: ThingId,
    name: z.string().trim().min(1).max(200),
    kind: z
      .string()
      .max(60)
      .optional()
      .openapi({ description: "What it is, such as a venue or a book" }),
    group: z.string().max(60).optional().openapi({ description: "Where the person has it now" }),
    facts: z
      .array(z.object({ name: Name, text: z.string().trim().min(1).max(500) }))
      .max(12)
      .openapi({ description: "What is known of it, the person's own note among them" }),
    hasPicture: z
      .boolean()
      .openapi({ description: "Pictures are never sent, only that there is one" }),
    hasPlace: z
      .boolean()
      .openapi({
        description: "Whether the iPhone can show it on a map. Where it is is never sent.",
      }),
    hasPage: z.boolean(),
  })
  .openapi("Thing", { description: "Something the person has collected" });
export type Thing = z.infer<typeof Thing>;

const Things = z.array(ThingId).min(1).max(100);
const Words = z
  .string()
  .refine((words) => words.trim() !== "", "Must not be blank")
  .min(1)
  .max(600)
  .openapi({
    description:
      "{#1.name} stands for the name of thing 1, and {#1.費用} for its fact of that name. The iPhone fills them in.",
  });
const Label = z.string().trim().min(1).max(40);

const deed = <T extends string, S extends z.ZodRawShape>(does: T, shape: S) =>
  z.object({ does: z.literal(does), ...shape });
export const Deed = z
  .discriminatedUnion("does", [
    deed("say", { words: Words }).openapi("SayDeed", {
      description: "Goes on talking, as if the person had said it",
    }),
    deed("open", { thing: ThingId }).openapi("OpenDeed"),
    deed("page", { thing: ThingId }).openapi("PageDeed", { description: "Opens its web page" }),
    deed("route", { things: Things }).openapi("RouteDeed", {
      description: "The way there, on the map",
    }),
    deed("move", {
      groups: z
        .array(z.object({ to: Name, things: Things }))
        .min(1)
        .max(12),
    }).openapi("MoveDeed", {
      description: "Puts things into groups, new ones where there is none of that name",
    }),
    deed("remove", { things: Things }).openapi("RemoveDeed", {
      description: "The iPhone always asks before it removes anything",
    }),
    deed("plan", { title: Words, at: Day, thing: ThingId.optional() }).openapi("PlanDeed", {
      description: "Puts it in the calendar",
    }),
    deed("todo", { title: Words, thing: ThingId.optional() }).openapi("TodoDeed"),
  ])
  .openapi("Deed", { description: "What a press does. Nothing is done without one." });
export type Deed = z.infer<typeof Deed>;

const Tone = z.enum(["normal", "quiet", "accent", "warn"]).openapi("Tone");
const Gap = z.enum(["none", "small", "medium", "large"]).openapi("Gap");
const part = <T extends string, S extends z.ZodRawShape>(name: T, shape: S) =>
  z.object({ part: z.literal(name), ...shape });

const TextPart = part("text", {
  text: Words,
  size: z.enum(["huge", "title", "body", "small"]).optional(),
  tone: Tone.optional(),
}).openapi("TextPart");
const PhotoPart = part("photo", {
  of: ThingId,
  shape: z.enum(["hero", "wide", "square", "tiny"]).optional(),
}).openapi("PhotoPart", { description: "A thing without a picture gets a sign of its kind" });
const IconPart = part("icon", {
  name: z.enum([
    "clock",
    "pin",
    "calendar",
    "check",
    "yen",
    "train",
    "walk",
    "gift",
    "home",
    "heart",
    "star",
    "cart",
    "book",
    "alert",
    "person",
    "sun",
  ]),
  tone: Tone.optional(),
}).openapi("IconPart");
const BadgePart = part("badge", { text: Words, tone: Tone.optional() }).openapi("BadgePart");
const MeterPart = part("meter", { value: z.number().min(0).max(1), tone: Tone.optional() }).openapi(
  "MeterPart",
  { description: "A bar as long as the value" },
);
const MapPart = part("map", { of: Things }).openapi("MapPart");
const LinePart = part("line", {}).openapi("LinePart");
const ButtonPart = part("button", { text: Label, deed: Deed }).openapi("ButtonPart");
const ChoicesPart = part("choices", { options: z.array(Label).min(2).max(8) }).openapi(
  "ChoicesPart",
  { description: "Pressing one says it" },
);
const ColumnPart = z
  .object({
    part: z.literal("column"),
    gap: Gap.optional(),
    get children() {
      return z.array(Part).min(1).max(40);
    },
  })
  .openapi("ColumnPart");
const RowPart = z
  .object({
    part: z.literal("row"),
    gap: Gap.optional(),
    align: z.enum(["top", "middle", "bottom"]).optional(),
    shares: z
      .array(z.number().min(0).max(12))
      .max(6)
      .optional()
      .openapi({ description: "How the children share the width. 0 takes only what it needs." }),
    get children() {
      return z.array(Part).min(1).max(6);
    },
  })
  .openapi("RowPart");
const GridPart = z
  .object({
    part: z.literal("grid"),
    columns: z.int().min(2).max(4),
    gap: Gap.optional(),
    get children() {
      return z.array(Part).min(1).max(60);
    },
  })
  .openapi("GridPart");
const ScrollPart = z
  .object({
    part: z.literal("scroll"),
    get children() {
      return z.array(Part).min(1).max(40);
    },
  })
  .openapi("ScrollPart", { description: "Goes sideways" });
const CardPart = z
  .object({
    part: z.literal("card"),
    id: z
      .string()
      .min(1)
      .max(60)
      .openapi({
        description:
          "The same card has the same id on every screen of a conversation, so that it can move",
      }),
    look: z.enum(["plain", "picked", "quiet"]).optional(),
    state: z
      .enum(["set", "tentative", "done"])
      .optional()
      .openapi({ description: "tentative: suggested, and not so yet" }),
    deed: Deed.optional(),
    get children() {
      return z.array(Part).min(1).max(20);
    },
  })
  .openapi("CardPart");

export const Part: z.ZodType<Part> = z
  .discriminatedUnion("part", [
    TextPart,
    PhotoPart,
    IconPart,
    BadgePart,
    MeterPart,
    MapPart,
    LinePart,
    ButtonPart,
    ChoicesPart,
    ColumnPart,
    RowPart,
    GridPart,
    ScrollPart,
    CardPart,
  ])
  .openapi("Part", {
    description: "What a screen is put together from. How each looks is the iPhone's to say.",
  });
export type Part =
  | z.infer<
      | typeof TextPart
      | typeof PhotoPart
      | typeof IconPart
      | typeof BadgePart
      | typeof MeterPart
      | typeof MapPart
      | typeof LinePart
      | typeof ButtonPart
      | typeof ChoicesPart
    >
  | { part: "column"; gap?: z.infer<typeof Gap> | undefined; children: Part[] }
  | {
      part: "row";
      gap?: z.infer<typeof Gap> | undefined;
      align?: "top" | "middle" | "bottom" | undefined;
      shares?: number[] | undefined;
      children: Part[];
    }
  | { part: "grid"; columns: number; gap?: z.infer<typeof Gap> | undefined; children: Part[] }
  | { part: "scroll"; children: Part[] }
  | {
      part: "card";
      id: string;
      look?: "plain" | "picked" | "quiet" | undefined;
      state?: "set" | "tentative" | "done" | undefined;
      deed?: Deed | undefined;
      children: Part[];
    };

export const Button = z.object({ text: Label, deed: Deed });
const Buttons = z
  .array(Button)
  .max(2)
  .openapi({
    description:
      "The first one is what is suggested. The iPhone adds one for answering in one's own words.",
  });

export const Screen = z
  .object({
    say: Words.openapi({ description: "The headline" }),
    note: Words.optional().openapi({ description: "A quieter line under it" }),
    view: Part.optional(),
    focus: ThingId.optional().openapi({ description: "The thing the screen is most about" }),
    buttons: Buttons,
  })
  .openapi("Screen");
export type Screen = z.infer<typeof Screen>;

export const ScreenInput = z
  .object({
    timeZone: MessageInput.shape.timeZone,
    language: SharedInput.shape.language,
    about: z
      .string()
      .trim()
      .min(1)
      .max(300)
      .openapi({ description: "Where in the app the person is" }),
    things: z.array(Thing).max(100),
    earlier: z
      .array(z.object({ said: z.string().trim().min(1).max(1000), screen: Screen }))
      .max(6)
      .openapi({ description: "What was said and shown before, oldest first" }),
    said: z.string().trim().min(1).max(1000),
  })
  .refine(({ things }) => new Set(things.map(({ id }) => id)).size === things.length, {
    error: "two things with one id",
  })
  .openapi("ScreenInput");
export type ScreenInput = z.infer<typeof ScreenInput>;

export const Happening = z
  .object({
    id: ThingId,
    at: z.iso.time({ precision: -1 }).openapi({ description: "When, on the person's clock" }),
    who: z.enum(["person", "perula", "other"]).openapi({ description: "Who did it" }),
    did: z.enum(["kept", "recorded", "changed", "finished"]),
    name: z.string().trim().min(1).max(200),
    place: z.string().max(60).optional().openapi({ description: "What it was put in" }),
    words: z
      .string()
      .max(500)
      .optional()
      .openapi({ description: "What the app or the person said of it" }),
    facts: z.array(z.object({ name: Name, text: z.string().trim().min(1).max(500) })).max(12),
  })
  .openapi("Happening", { description: "One thing that came about in perula that day" });
export type Happening = z.infer<typeof Happening>;

export const DayInput = z
  .object({
    timeZone: MessageInput.shape.timeZone,
    language: SharedInput.shape.language,
    date: z.iso.date().openapi({ description: "The day to write about" }),
    happened: z.array(Happening).min(1).max(60).openapi({ description: "In the order it came" }),
  })
  .refine(({ happened }) => new Set(happened.map(({ id }) => id)).size === happened.length, {
    error: "two things with one id",
  })
  .openapi("DayInput");
export type DayInput = z.infer<typeof DayInput>;

export const DayArticle = z
  .object({
    title: z.string(),
    parts: z.array(
      z.object({
        heading: z.string().optional().openapi({ description: "None where the title says it" }),
        words: z.string(),
        of: z.array(ThingId).openapi({ description: "What it tells of" }),
      }),
    ),
    rest: z
      .array(ThingId)
      .openapi({ description: "What no part tells of. The app lists it, so nothing is missed." }),
  })
  .openapi("DayArticle", { description: "One day, to be read like a short article" });
export type DayArticle = z.infer<typeof DayArticle>;

export const PocketLooksInput = z
  .object({
    timeZone: MessageInput.shape.timeZone,
    names: z
      .array(z.string().trim().min(1).max(60))
      .min(1)
      .max(50)
      .openapi({ description: "What the pockets are called. Never what is in them" }),
  })
  .openapi("PocketLooksInput");
export type PocketLooksInput = z.infer<typeof PocketLooksInput>;

export const PocketLooks = z
  .object({
    looks: z
      .array(
        z.object({
          icon: z
            .string()
            .openapi({ description: "One the iPhone has, or one of a newer version of it" }),
          color: z.string(),
        }),
      )
      .openapi({ description: "One for each name, in the order of the names" }),
  })
  .openapi("PocketLooks");
export type PocketLooks = z.infer<typeof PocketLooks>;

export const QuietDayInput = z
  .object({
    timeZone: MessageInput.shape.timeZone,
    language: SharedInput.shape.language,
    date: z.iso.date().openapi({ description: "The day nothing came about on" }),
    likes: z
      .array(z.string().trim().min(1).max(40))
      .max(5)
      .openapi({
        description: "Fields the person seems to like, such as cafes. Never what they kept",
      }),
    pockets: z
      .array(
        z.object({
          name: z.string().trim().min(1).max(60),
          holds: z.int().min(0).openapi({ description: "How many things" }),
          kinds: z
            .array(z.string().trim().min(1).max(40))
            .max(5)
            .openapi({ description: "Of the things in it, the most common first" }),
        }),
      )
      .max(12)
      .default([])
      .openapi({ description: "The one added to last comes first. Never what is in them" }),
    titles: z
      .array(z.string().trim().min(1).max(100))
      .max(14)
      .openapi({ description: "Of the last ones, so that none is written twice" }),
  })
  .openapi("QuietDayInput");
export type QuietDayInput = z.infer<typeof QuietDayInput>;

export const FoundArticle = z
  .object({
    title: z.string(),
    parts: z
      .array(
        z.object({
          heading: z.string().optional(),
          words: z.string(),
          sources: z.array(z.object({ title: z.string(), url: z.url() })).min(1),
        }),
      )
      .min(1),
  })
  .openapi("FoundArticle", { description: "Something found on the web, and where" });
export type FoundArticle = z.infer<typeof FoundArticle>;

const told = <T extends string, S extends z.ZodRawShape>(type: T, shape: S) =>
  z.object({ type: z.literal(type), ...shape });
export const Told = z
  .discriminatedUnion("type", [
    told("words", { words: z.string() }).openapi("ToldWords", {
      description: "More of the answer's words, to go right after the last",
    }),
    told("drawing", {}).openapi("ToldDrawing", {
      description: "A piece of UI is on its way, and belongs here among the words",
    }),
    told("piece", { view: Part.optional(), buttons: Buttons }).openapi("ToldPiece"),
    told("tool", { made: z.string(), data: z.string() }).openapi("ToldTool", {
      description:
        "A small screen to press, in the place of a piece. Both are JSON for the iPhone's engine: how it is made, and the tables it goes over. It was pressed at random before it was sent.",
    }),
    told("lost", {}).openapi("ToldLost", {
      description: "The piece on its way could not be shown",
    }),
    told("end", { answer: z.string() }).openapi("ToldEnd", {
      description: "The whole answer as it was written, to be sent along with what is said next",
    }),
  ])
  .openapi("Told", { description: "One step of an answer. An answer without an end broke off." });
export type Told = z.infer<typeof Told>;

export const Voice = z
  .discriminatedUnion("from", [
    z
      .object({ from: z.literal("ours"), name: z.enum(["usual", "polite", "brief", "lively"]) })
      .openapi("OurVoice"),
    z
      .object({ from: z.literal("person"), words: z.string().trim().min(1).max(200) })
      .openapi("OwnVoice", {
        description:
          "How the person wants to be talked to, in their own words. It changes how things are said, never what is done or true.",
      }),
  ])
  .openapi("Voice");
export type Voice = z.infer<typeof Voice>;

export const TalkInput = z
  .object({
    timeZone: MessageInput.shape.timeZone,
    language: SharedInput.shape.language,
    about: z
      .string()
      .trim()
      .min(1)
      .max(600)
      .openapi({ description: "Where in the app the person began to talk" }),
    things: z.array(Thing).max(100).openapi({ description: "What is there" }),
    earlier: z
      .array(
        z.object({
          said: z.string().trim().min(1).max(2000),
          answer: z.string().trim().min(1).max(40_000),
        }),
      )
      .max(12)
      .openapi({ description: "What was said and answered before, oldest first" }),
    canPress: z
      .boolean()
      .optional()
      .openapi({
        description: "Whether the app can show a ToldTool. One that can't is sent none.",
      }),
    pressed: z
      .string()
      .max(20_000)
      .optional()
      .openapi({
        description:
          "JSON: where the state of the last answer's tool stands after the person's presses",
      }),
    said: z.string().trim().min(1).max(2000),
    voice: Voice.optional().openapi({ description: "The usual one when left out" }),
  })
  .refine(({ things }) => new Set(things.map(({ id }) => id)).size === things.length, {
    error: "two things with one id",
  })
  .openapi("TalkInput");
export type TalkInput = z.infer<typeof TalkInput>;

/** JSON inside of a string. */
function written<T extends z.ZodType>(schema: T, most: number) {
  return z
    .string()
    .max(most, { abort: true })
    .transform((text, context): unknown => {
      try {
        return JSON.parse(text);
      } catch {
        context.addIssue({ code: "custom", message: "not JSON" });
        return z.NEVER;
      }
    })
    .pipe(schema);
}

/** What Claude made in one step, as the iPhone sends it back. The words and the thinking are Claude's own. */
export const MadeStep = z
  .array(
    z.discriminatedUnion("type", [
      z.strictObject({ type: z.literal("text"), text: z.string().min(1) }),
      z.strictObject({ type: z.literal("thinking"), thinking: z.string(), signature: z.string() }),
      z.strictObject({ type: z.literal("redacted_thinking"), data: z.string() }),
      z.strictObject({
        type: z.literal("tool_use"),
        id: z.string().min(1),
        name: z.string().min(1),
        input: z.record(z.string(), z.unknown()),
      }),
    ]),
  )
  .min(1);
export type MadeStep = z.infer<typeof MadeStep>;

/** After this many the answer has to come. */
export const MOST_STEPS = 8;
export const MOST_CALLS = 20;
const Step = z
  .object({
    made: written(MadeStep, 100_000).openapi({
      type: "string",
      maxLength: 100_000,
      description: "What the step before ended with, as it came",
    }),
    results: z
      .array(
        z.object({
          id: z.string().min(1).max(200),
          output: z.string().max(20_000),
          failed: z.boolean(),
        }),
      )
      .min(1)
      .max(MOST_CALLS),
  })
  .refine(
    ({ made, results }) => {
      const calls = made.flatMap((block) => (block.type === "tool_use" ? [block.id] : []));
      return (
        calls.length === results.length && calls.every((id, index) => results[index]?.id === id)
      );
    },
    { error: "a result for each call, in the same order" },
  );

const PersonName = z.string().trim().min(1).max(60);
export const Company = z
  .object({
    me: PersonName.openapi({ description: "Whoever called the agent, from whose iPhone this is" }),
    others: z.array(PersonName).min(1).max(20),
    heard: z
      .array(
        z.object({
          who: PersonName.optional().openapi({ description: "Nothing for the agent itself" }),
          words: z.string().trim().min(1).max(2000),
        }),
      )
      .max(40)
      .openapi({ description: "What was said before, oldest first" }),
  })
  .openapi("Company", { description: "Those in the conversation, who all read the answer" });

export const TurnInput = z
  .object({
    id: MessageInput.shape.id.openapi({
      description:
        "The question's own. All steps of its answer count as one of the day's messages.",
    }),
    timeZone: MessageInput.shape.timeZone,
    language: SharedInput.shape.language,
    askedAt: z.iso
      .datetime({ offset: true })
      .refine((at) => at > "2020" && at < "2100", { error: "no time an iPhone can be at" })
      .openapi({ description: "When it was asked, the same in every step" }),
    about: TalkInput.shape.about,
    overview: z
      .string()
      .max(20_000)
      .openapi({ description: "What there is, as cards.mjs tells it, the same in every step" }),
    earlier: TalkInput.shape.earlier,
    said: TalkInput.shape.said,
    voice: Voice.optional().openapi({ description: "The usual one when left out" }),
    name: PersonName.optional().openapi({
      description: "What the person calls the agent. perula when left out",
    }),
    company: Company.optional().openapi({
      description: "In a conversation with others, where the agent is asked only when it is called",
    }),
    hearsDoing: z
      .boolean()
      .optional()
      .openapi({
        description: "Whether TurnedDoing is understood. An iPhone that leaves it out is sent none",
      }),
    steps: z
      .array(Step)
      .max(MOST_STEPS)
      .openapi({ description: "What was made and done for this question so far, oldest first" }),
  })
  .openapi("TurnInput");
export type TurnInput = z.infer<typeof TurnInput>;

/** What a step can be doing, for the iPhone to draw. */
export const DOINGS = ["look", "read", "plan", "place", "sum", "write", "remember", "lay"] as const;

export const Turned = z
  .discriminatedUnion("type", [
    told("words", { words: z.string() }).openapi("TurnedWords", {
      description: "More of the answer's words, to go right after the last",
    }),
    told("doing", {
      kind: z.enum(DOINGS),
      words: z
        .string()
        .optional()
        .openapi({
          description:
            "What is being done, for the person to read. Left out where Claude gave none",
        }),
    }).openapi("TurnedDoing", {
      description: "What a call is about to do, told while Claude still writes it",
    }),
    told("call", {
      id: z.string(),
      name: z.enum(["run", "show"]),
      input: z.string().openapi({ description: "JSON" }),
    }).openapi("TurnedCall", {
      description: "For the iPhone to carry out once the step has ended",
    }),
    told("end", { made: z.string() }).openapi("TurnedEnd", {
      description:
        "The step is whole. With calls in it, their results are sent along with it to take the next step, unless one of them showed the answer.",
    }),
  ])
  .openapi("Turned", { description: "A step without an end broke off." });
export type Turned = z.infer<typeof Turned>;

const Rows = z
  .array(z.looseObject({ id: z.string() }))
  .refine((rows) => new Set(rows.map(({ id }) => id)).size === rows.length);
/** Tables, each a list of rows with an id of their own, and single values. */
export const Tabled = z
  .object({ people: Rows.optional(), total: z.int().nonnegative().optional() })
  .catchall(z.union([Rows, z.string(), z.number(), z.boolean(), z.null()]));
const Tables = written(Tabled, 20_000);
export type Tables = z.infer<typeof Tables>;
export const ToolInput = z
  .object({
    timeZone: MessageInput.shape.timeZone,
    language: SharedInput.shape.language,
    about: z.string().max(600).openapi({ description: "What the person is looking at" }),
    data: Tables.openapi({
      type: "string",
      maxLength: 20_000,
      description:
        "A JSON object: tables, each a list of rows with an id of their own, and single values. The screen points at them. A total to split is in whole yen.",
    }),
    earlier: z
      .array(z.object({ said: z.string().max(2000), tool: z.string().min(1).max(20_000) }))
      .max(6)
      .openapi({ description: "What was said before, each with the tool that came of it" }),
    pressed: z
      .string()
      .max(20_000)
      .optional()
      .openapi({
        description: "JSON: where the last tool's state stands after the person's presses",
      }),
    said: z.string().trim().min(1).max(2000),
  })
  .openapi("ToolInput");
export type ToolInput = z.infer<typeof ToolInput>;

export const Tool = z
  .object({
    tool: z
      .string()
      .openapi({
        description:
          "JSON: say, and, when there is something to press, people, state, and view, as the iPhone's engine reads them. It was pressed at random before it was sent.",
      }),
  })
  .openapi("Tool");
export type Tool = z.infer<typeof Tool>;

export const Problem = z
  .object({
    code: z.enum([
      "invalid",
      "signedOut",
      "notFound",
      "dailyLimit",
      "tooLarge",
      "taken",
      "ended",
      "full",
      "viewOnly",
      "notYours",
      "noPicture",
      "tooMany",
      "broken",
    ]),
  })
  .openapi("Problem");
export type Problem = z.infer<typeof Problem>;

function isTimeZone(name: string): boolean {
  try {
    new Intl.DateTimeFormat("en", { timeZone: name });
    return true;
  } catch (error) {
    if (error instanceof RangeError) return false;
    throw error;
  }
}
