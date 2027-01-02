import { createRoute, OpenAPIHono } from "@hono/zod-openapi";
import type { Context } from "hono";
import { bodyLimit } from "hono/body-limit";
import { createMiddleware } from "hono/factory";
import { HTTPException } from "hono/http-exception";
import { routePath } from "hono/route";
import { z } from "zod";
import { Caller, LetInInput } from "./agent/door";
import { agentAt, withWayIn } from "./agent/way-in";
import {
  Answer,
  Conversation,
  DayArticle,
  DayInput,
  FoundArticle,
  MessageId,
  MessageInput,
  NotebookInput,
  NotebookReading,
  PocketLooks,
  PocketLooksInput,
  PhoneReply,
  PhoneRequest,
  Problem,
  QuietDayInput,
  Screen,
  ScreenInput,
  SharedInput,
  SharedReading,
  SignedIn,
  SignInInput,
  TalkInput,
  Told,
  Tool,
  ToolInput,
  Turned,
  TurnInput,
} from "./contract";
import { writeFound } from "./day/finding";
import { writeDay } from "./day/writing";
import { ERASED } from "./erased";
import {
  AgreeInput,
  Entries,
  EntriesInput,
  GuestInput,
  InviteInput,
  Meeting,
  MeetingId,
  Note,
  PictureId,
  RoomId,
  RoomRead,
  SpaceId,
  SpaceInput,
} from "./link/contract";
import { readForNotebook } from "./notebook/reading";
import { chooseLooks } from "./pocket/looks";
import { composeScreen } from "./screen/composing";
import { readShared } from "./shared/reading";
import { eventsOf } from "./talk/events";
import { talk } from "./talk/talking";
import { makeTool } from "./tool/making";
import { turn } from "./turn/turning";
import { CHECKER, personFromApple, personFromSession, sessionFor } from "./signin";

export { AgentDoor } from "./agent/door";
export { AgentSafe } from "./agent/safe";
export { Assistant } from "./assistant/assistant";
export { MeetingPlace } from "./link/meeting";
export { PictureShelf } from "./link/pictures";
export { Room } from "./link/room";
export { SharedSpace } from "./link/space";

/** A picture for a notebook, with its words and every notebook's fields, needs more than half of this. */
const LARGEST_BODY = 1024 * 1024;

type Hono = { Bindings: Env; Variables: { person: string } };
const problem = (code: Problem["code"]): Problem => ({ code });
const problemResponse = (description: string) => ({
  description,
  content: { "application/json": { schema: Problem } },
});
const body = <T extends z.ZodType>(schema: T) => ({
  body: { required: true, content: { "application/json": { schema } } },
});

const app = new OpenAPIHono<Hono>({
  defaultHook: (result, c) => (result.success ? undefined : c.json(problem("invalid"), 400)),
});

app.onError((error, c) => {
  if (error instanceof HTTPException && error.status === 400)
    return c.json(problem("invalid"), 400);
  // The message may hold what the person wrote, so only the kind of error is logged.
  console.error(JSON.stringify({ event: "request_failed", path: routePath(c), error: error.name }));
  return c.json(problem("broken"), 500);
});
app.notFound((c) => c.json(problem("notFound"), 404));
app.post("*", async (c, next) => {
  const type = c.req.header("content-type")?.split(";")[0]?.trim().toLowerCase();
  return type === "application/json" ? next() : c.json(problem("invalid"), 400);
});
app.use(bodyLimit({ maxSize: LARGEST_BODY, onError: (c) => c.json(problem("tooLarge"), 413) }));

app.openAPIRegistry.registerComponent("securitySchemes", "session", {
  type: "http",
  scheme: "bearer",
});
const security = [{ session: [] }];
const invalid = problemResponse("The request does not match this document");
const signedOut = problemResponse("Sign in again");
const anywhere = {
  413: problemResponse("The request is over 1 MiB"),
  500: problemResponse("The server failed"),
};

/** The check that runs after each deploy has a secret of its own, which opens what one made-up person has and no one else's. */
async function checker(token: string, env: Env): Promise<string | undefined> {
  const person = await personFromSession(token, env.CHECK_SECRET);
  return person === CHECKER ? person : undefined;
}

const signedIn = createMiddleware<Hono>(async (c, next) => {
  const token = c.req.header("authorization")?.match(/^Bearer (.+)$/)?.[1];
  const person =
    token &&
    ((await personFromSession(token, c.env.SESSION_SECRET)) ?? (await checker(token, c.env)));
  if (!person) return c.json(problem("signedOut"), 401);
  c.set("person", person);
  return next();
});
const assistantOf = (c: Context<Hono>) => c.executionCtx.exports.Assistant.getByName(c.var.person);

const answerStream = {
  description: "Server-Sent Events. Each one holds an Answer, the whole of it so far.",
  content: { "text/event-stream": { schema: Answer } },
};
const eventStream = (stream: ReadableStream<Uint8Array>) =>
  new Response(stream, {
    headers: { "content-type": "text/event-stream", "cache-control": "no-store" },
  });

app.openapi(
  createRoute({
    method: "post",
    path: "/v1/sessions",
    operationId: "signIn",
    request: body(SignInInput),
    responses: {
      200: { description: "Signed in", content: { "application/json": { schema: SignedIn } } },
      400: invalid,
      401: problemResponse("Apple did not vouch for this token"),
      ...anywhere,
    },
  }),
  async (c) => {
    const { identityToken, nonce } = c.req.valid("json");
    const person = await personFromApple(identityToken, nonce, c.env.APPLE_CLIENT_ID);
    if (!person) return c.json(problem("signedOut"), 401);
    return c.json({ token: await sessionFor(person, c.env.SESSION_SECRET) }, 200);
  },
);

app.openapi(
  createRoute({
    method: "post",
    path: "/v1/messages",
    operationId: "sendMessage",
    security,
    middleware: signedIn,
    request: body(MessageInput),
    responses: {
      200: answerStream,
      400: invalid,
      401: signedOut,
      404: problemResponse("Sent before, and too old to read again"),
      429: problemResponse("Today's messages are used up"),
      ...anywhere,
    },
  }),
  async (c) => {
    const answer = await assistantOf(c).ask(c.req.valid("json"));
    if (answer === "dailyLimit") return c.json(problem(answer), 429);
    if (answer === "notFound") return c.json(problem(answer), 404);
    return eventStream(answer);
  },
);

app.openapi(
  createRoute({
    method: "get",
    path: "/v1/messages/{messageId}/answer",
    operationId: "followAnswer",
    security,
    middleware: signedIn,
    request: { params: z.object({ messageId: MessageId }) },
    responses: {
      200: answerStream,
      400: invalid,
      401: signedOut,
      404: problemResponse("No such message"),
      ...anywhere,
    },
  }),
  async (c) => {
    const stream = await assistantOf(c).follow(c.req.valid("param").messageId);
    return stream ? eventStream(stream) : c.json(problem("notFound"), 404);
  },
);

app.openapi(
  createRoute({
    method: "post",
    path: "/v1/messages/{messageId}/phone-requests/{requestId}/reply",
    operationId: "replyToPhoneRequest",
    security,
    middleware: signedIn,
    request: {
      params: z.object({ messageId: MessageId, requestId: PhoneRequest.shape.id }),
      ...body(PhoneReply),
    },
    responses: {
      200: answerStream,
      400: invalid,
      401: signedOut,
      404: problemResponse("No such message"),
      ...anywhere,
    },
  }),
  async (c) => {
    const { messageId, requestId } = c.req.valid("param");
    const stream = await assistantOf(c).reply(messageId, requestId, c.req.valid("json"));
    return stream ? eventStream(stream) : c.json(problem("notFound"), 404);
  },
);

app.openapi(
  createRoute({
    method: "get",
    path: "/v1/conversation",
    operationId: "readConversation",
    security,
    middleware: signedIn,
    responses: {
      200: {
        description: "The newest exchanges",
        content: { "application/json": { schema: Conversation } },
      },
      401: signedOut,
      ...anywhere,
    },
  }),
  async (c) => c.json({ exchanges: await assistantOf(c).conversation() }, 200),
);

app.openapi(
  createRoute({
    method: "delete",
    path: "/v1/conversation",
    operationId: "deleteConversation",
    security,
    middleware: signedIn,
    responses: {
      204: { description: "Every message and answer is deleted" },
      401: signedOut,
      ...anywhere,
    },
  }),
  async (c) => {
    try {
      await assistantOf(c).erase();
    } catch (error) {
      // The object ends itself once everything is deleted, and that is how the call comes back.
      if (!(error instanceof Error && error.message.includes(ERASED))) throw error;
    }
    await assistantOf(c).forgetTimes();
    return c.body(null, 204);
  },
);

app.openapi(
  createRoute({
    method: "post",
    path: "/v1/shared-readings",
    operationId: "readShared",
    description:
      "Reads what a shared page, post, or picture is about. It counts as one of the day's messages, and nothing of it is kept.",
    security,
    middleware: signedIn,
    request: body(SharedInput),
    responses: {
      200: {
        description: "What was found in it",
        content: { "application/json": { schema: SharedReading } },
      },
      400: invalid,
      401: signedOut,
      429: problemResponse("Today's messages are used up"),
      ...anywhere,
    },
  }),
  async (c) => {
    const shared = c.req.valid("json");
    if (!(await assistantOf(c).spend(shared.timeZone))) return c.json(problem("dailyLimit"), 429);
    return c.json(await readShared(shared, c.env.MODEL, c.env.ANTHROPIC_API_KEY), 200);
  },
);

app.openapi(
  createRoute({
    method: "post",
    path: "/v1/notebook-readings",
    operationId: "readForNotebook",
    description:
      "Reads what the person asked for, with or without a picture, and says what to do about it with their notebooks. It counts as one of the day's messages, and nothing of it is kept.",
    security,
    middleware: signedIn,
    request: body(NotebookInput),
    responses: {
      200: {
        description: "What to do about it",
        content: { "application/json": { schema: NotebookReading } },
      },
      400: invalid,
      401: signedOut,
      429: problemResponse("Today's messages are used up"),
      ...anywhere,
    },
  }),
  async (c) => {
    const asked = c.req.valid("json");
    if (!(await assistantOf(c).spend(asked.timeZone))) return c.json(problem("dailyLimit"), 429);
    return c.json(await readForNotebook(asked, c.env.MODEL, c.env.ANTHROPIC_API_KEY), 200);
  },
);

app.openapi(
  createRoute({
    method: "post",
    path: "/v1/pocket-looks",
    operationId: "choosePocketLooks",
    description:
      "Chooses an icon and a color for pockets by what they are called. It counts as one of the day's messages, and nothing of it is kept.",
    security,
    middleware: signedIn,
    request: body(PocketLooksInput),
    responses: {
      200: {
        description: "How each is to look",
        content: { "application/json": { schema: PocketLooks } },
      },
      400: invalid,
      401: signedOut,
      429: problemResponse("Today's messages are used up"),
      ...anywhere,
    },
  }),
  async (c) => {
    const asked = c.req.valid("json");
    if (!(await assistantOf(c).spend(asked.timeZone))) return c.json(problem("dailyLimit"), 429);
    return c.json(await chooseLooks(asked, c.env.MODEL, c.env.ANTHROPIC_API_KEY), 200);
  },
);

app.openapi(
  createRoute({
    method: "post",
    path: "/v1/screens",
    operationId: "composeScreen",
    description:
      "Answers what the person said about the things they collected, with a screen put together for it. It counts as one of the day's messages, and nothing of it is kept.",
    security,
    middleware: signedIn,
    request: body(ScreenInput),
    responses: {
      200: { description: "What to show", content: { "application/json": { schema: Screen } } },
      400: invalid,
      401: signedOut,
      429: problemResponse("Today's messages are used up"),
      ...anywhere,
    },
  }),
  async (c) => {
    const asked = c.req.valid("json");
    if (!(await assistantOf(c).spend(asked.timeZone))) return c.json(problem("dailyLimit"), 429);
    return c.json(await composeScreen(asked, c.env.MODEL, c.env.ANTHROPIC_API_KEY), 200);
  },
);

app.openapi(
  createRoute({
    method: "post",
    path: "/v1/days",
    operationId: "writeDay",
    description:
      "Writes what came about in perula on one day as a short article. It counts as one of the day's messages, and nothing of it is kept.",
    security,
    middleware: signedIn,
    request: body(DayInput),
    responses: {
      200: { description: "The article", content: { "application/json": { schema: DayArticle } } },
      400: invalid,
      401: signedOut,
      429: problemResponse("Today's messages are used up"),
      ...anywhere,
    },
  }),
  async (c) => {
    const day = c.req.valid("json");
    if (!(await assistantOf(c).spend(day.timeZone))) return c.json(problem("dailyLimit"), 429);
    return c.json(await writeDay(day, c.env.MODEL, c.env.ANTHROPIC_API_KEY), 200);
  },
);

app.openapi(
  createRoute({
    method: "post",
    path: "/v1/days/quiet",
    operationId: "writeQuietDay",
    description:
      "Finds something on the web to read on a day nothing came about, and says where it is from. It counts as one of the day's messages, and nothing of it is kept.",
    security,
    middleware: signedIn,
    request: body(QuietDayInput),
    responses: {
      200: {
        description: "The article",
        content: { "application/json": { schema: FoundArticle } },
      },
      400: invalid,
      401: signedOut,
      429: problemResponse("Today's messages are used up"),
      ...anywhere,
    },
  }),
  async (c) => {
    const day = c.req.valid("json");
    if (!(await assistantOf(c).spend(day.timeZone))) return c.json(problem("dailyLimit"), 429);
    return c.json(await writeFound(day, c.env.MODEL, c.env.ANTHROPIC_API_KEY), 200);
  },
);

app.openapi(
  createRoute({
    method: "post",
    path: "/v1/talks",
    operationId: "talk",
    description:
      "Answers what the person said about what they are looking at, in words with pieces of UI among them. It counts as one of the day's messages, and nothing of it is kept.",
    security,
    middleware: signedIn,
    request: body(TalkInput),
    responses: {
      200: {
        description: "Server-Sent Events. Each one holds a Told, the next step of the answer.",
        content: { "text/event-stream": { schema: Told } },
      },
      400: invalid,
      401: signedOut,
      429: problemResponse("Today's messages are used up"),
      ...anywhere,
    },
  }),
  async (c) => {
    const asked = c.req.valid("json");
    if (!(await assistantOf(c).spend(asked.timeZone))) return c.json(problem("dailyLimit"), 429);
    return eventStream(
      eventsOf((signal) => talk(asked, c.env.MODEL, c.env.ANTHROPIC_API_KEY, signal)),
    );
  },
);

app.openapi(
  createRoute({
    method: "post",
    path: "/v1/turns",
    operationId: "takeTurn",
    description:
      "Takes one step of an answer. Claude can call on what the iPhone keeps, which carries it out and asks for the next step with all that was done so far. Nothing of it is kept.",
    security,
    middleware: signedIn,
    request: body(TurnInput),
    responses: {
      200: {
        description: "Server-Sent Events. Each one holds a Turned.",
        content: { "text/event-stream": { schema: Turned } },
      },
      400: invalid,
      401: signedOut,
      429: problemResponse("Today's messages are used up, or this one took too many steps"),
      ...anywhere,
    },
  }),
  async (c) => {
    const asked = c.req.valid("json");
    if (!(await assistantOf(c).step(asked.id, asked.timeZone)))
      return c.json(problem("dailyLimit"), 429);
    return eventStream(
      eventsOf((signal) => turn(asked, c.env.MODEL, c.env.ANTHROPIC_API_KEY, signal)),
    );
  },
);

app.openapi(
  createRoute({
    method: "post",
    path: "/v1/tools",
    operationId: "makeTool",
    description:
      "Puts together a small screen to press for what the person has to settle, such as who pays for what on a receipt. The iPhone does its sums. It counts as one of the day's messages, and nothing of it is kept.",
    security,
    middleware: signedIn,
    request: body(ToolInput),
    responses: {
      200: {
        description: "The tool, or words alone",
        content: { "application/json": { schema: Tool } },
      },
      400: invalid,
      401: signedOut,
      429: problemResponse("Today's messages are used up"),
      ...anywhere,
    },
  }),
  async (c) => {
    const asked = c.req.valid("json");
    if (!(await assistantOf(c).spend(asked.timeZone))) return c.json(problem("dailyLimit"), 429);
    return c.json(await makeTool(asked, c.env.MODEL, c.env.ANTHROPIC_API_KEY), 200);
  },
);

// Two people

const meetingOf = (c: Context<Hono>, id: string) =>
  c.executionCtx.exports.MeetingPlace.getByName(id);
const spaceOf = (c: Context<Hono>, id: string) => c.executionCtx.exports.SharedSpace.getByName(id);
const done = { description: "Done" };
const gone = problemResponse("Not there, or not for this person");
const taken = problemResponse("Someone was there before");
const ended = problemResponse("The other person left");
const viewOnly = problemResponse("The other person only shows this");
const full = problemResponse("There is no more room in this space");
const meetingPath = { params: z.object({ meetingId: MeetingId }) };
const spacePath = { params: z.object({ spaceId: SpaceId }) };

app.openapi(
  createRoute({
    method: "post",
    path: "/v1/meetings",
    operationId: "invite",
    security,
    middleware: signedIn,
    request: body(InviteInput),
    responses: { 204: done, 400: invalid, 401: signedOut, 409: taken, ...anywhere },
  }),
  async (c) => {
    const { id, note } = c.req.valid("json");
    return (await meetingOf(c, id).invite(c.var.person, note))
      ? c.body(null, 204)
      : c.json(problem("taken"), 409);
  },
);
app.openapi(
  createRoute({
    method: "get",
    path: "/v1/meetings/{meetingId}",
    operationId: "seeMeeting",
    security,
    middleware: signedIn,
    request: meetingPath,
    responses: {
      200: {
        description: "How far it has come",
        content: { "application/json": { schema: Meeting } },
      },
      400: invalid,
      401: signedOut,
      404: gone,
      ...anywhere,
    },
  }),
  async (c) => {
    const meeting = await meetingOf(c, c.req.valid("param").meetingId).see(c.var.person);
    return meeting ? c.json(meeting, 200) : c.json(problem("notFound"), 404);
  },
);
app.openapi(
  createRoute({
    method: "put",
    path: "/v1/meetings/{meetingId}/guest",
    operationId: "comeToMeeting",
    security,
    middleware: signedIn,
    request: { ...meetingPath, ...body(Note) },
    responses: { 204: done, 400: invalid, 401: signedOut, 404: gone, 409: taken, ...anywhere },
  }),
  async (c) => {
    const came = await meetingOf(c, c.req.valid("param").meetingId).come(
      c.var.person,
      c.req.valid("json").note,
    );
    if (came === "notFound") return c.json(problem("notFound"), 404);
    return came === "came" ? c.body(null, 204) : c.json(problem("taken"), 409);
  },
);
app.openapi(
  createRoute({
    method: "put",
    path: "/v1/meetings/{meetingId}/opening",
    operationId: "openMeeting",
    security,
    middleware: signedIn,
    request: { ...meetingPath, ...body(Note) },
    responses: { 204: done, 400: invalid, 401: signedOut, 404: gone, ...anywhere },
  }),
  async (c) =>
    (await meetingOf(c, c.req.valid("param").meetingId).open(
      c.var.person,
      c.req.valid("json").note,
    ))
      ? c.body(null, 204)
      : c.json(problem("notFound"), 404),
);
app.openapi(
  createRoute({
    method: "put",
    path: "/v1/meetings/{meetingId}/space",
    operationId: "agree",
    description: "The host's yes, which makes the space of the two.",
    security,
    middleware: signedIn,
    request: { ...meetingPath, ...body(AgreeInput) },
    responses: { 204: done, 400: invalid, 401: signedOut, 404: gone, 409: taken, ...anywhere },
  }),
  async (c) => {
    const { space } = c.req.valid("json");
    const meeting = meetingOf(c, c.req.valid("param").meetingId);
    const yes = await meeting.agree(c.var.person, space);
    if (!yes) return c.json(problem("notFound"), 404);
    // Made before, it isn't made again: the two may have left it since.
    if (yes.isMade) return c.body(null, 204);
    if (!(await spaceOf(c, space).found(yes.people))) {
      await meeting.refuse(space);
      return c.json(problem("taken"), 409);
    }
    // Even when the meeting ended meanwhile, the space stays: the same yes, sent twice, may have put the two in it already.
    await meeting.made(space);
    return c.body(null, 204);
  },
);
app.openapi(
  createRoute({
    method: "delete",
    path: "/v1/meetings/{meetingId}",
    operationId: "endMeeting",
    security,
    middleware: signedIn,
    request: meetingPath,
    responses: { 204: done, 400: invalid, 401: signedOut, 404: gone, ...anywhere },
  }),
  async (c) =>
    (await meetingOf(c, c.req.valid("param").meetingId).end(c.var.person))
      ? c.body(null, 204)
      : c.json(problem("notFound"), 404),
);
app.openapi(
  createRoute({
    method: "post",
    path: "/v1/spaces",
    operationId: "makeSpace",
    security,
    middleware: signedIn,
    request: body(SpaceInput),
    responses: { 204: done, 400: invalid, 401: signedOut, 404: gone, 409: taken, ...anywhere },
  }),
  async (c) => {
    const { id, like, isViewing } = c.req.valid("json");
    const people = await spaceOf(c, like).people(c.var.person);
    if (!people) return c.json(problem("notFound"), 404);
    return (await spaceOf(c, id).found(people, isViewing ? { writer: c.var.person } : {}))
      ? c.body(null, 204)
      : c.json(problem("taken"), 409);
  },
);
app.openapi(
  createRoute({
    method: "post",
    path: "/v1/spaces/{spaceId}/entries",
    operationId: "putEntries",
    security,
    middleware: signedIn,
    request: { ...spacePath, ...body(EntriesInput) },
    responses: {
      204: done,
      400: invalid,
      401: signedOut,
      403: viewOnly,
      404: gone,
      409: full,
      410: ended,
      ...anywhere,
    },
  }),
  async (c) => {
    const put = await spaceOf(c, c.req.valid("param").spaceId).put(
      c.var.person,
      c.req.valid("json").entries,
    );
    if (put === "notFound") return c.json(problem("notFound"), 404);
    if (put === "viewOnly") return c.json(problem("viewOnly"), 403);
    if (put === "full") return c.json(problem("full"), 409);
    return put === "put" ? c.body(null, 204) : c.json(problem("ended"), 410);
  },
);
app.openapi(
  createRoute({
    method: "get",
    path: "/v1/spaces/{spaceId}/entries",
    operationId: "readEntries",
    security,
    middleware: signedIn,
    request: {
      ...spacePath,
      query: z.object({ after: z.coerce.number().int().min(0).default(0) }),
    },
    responses: {
      200: { description: "What came after", content: { "application/json": { schema: Entries } } },
      400: invalid,
      401: signedOut,
      404: gone,
      ...anywhere,
    },
  }),
  async (c) => {
    const found = await spaceOf(c, c.req.valid("param").spaceId).read(
      c.var.person,
      c.req.valid("query").after,
    );
    return found ? c.json(found, 200) : c.json(problem("notFound"), 404);
  },
);
app.openapi(
  createRoute({
    method: "delete",
    path: "/v1/spaces/{spaceId}",
    operationId: "leaveSpace",
    security,
    middleware: signedIn,
    request: spacePath,
    responses: { 204: done, 400: invalid, 401: signedOut, 404: gone, ...anywhere },
  }),
  async (c) =>
    (await spaceOf(c, c.req.valid("param").spaceId).leave(c.var.person))
      ? c.body(null, 204)
      : c.json(problem("notFound"), 404),
);

// Talks among several people

const roomOf = (c: Context<Hono>, id: string) => c.executionCtx.exports.Room.getByName(id);
const roomPath = { params: z.object({ roomId: RoomId }) };
const notYours = problemResponse(
  "Someone else has said something in it, which is not this person's to show",
);

app.openapi(
  createRoute({
    method: "put",
    path: "/v1/rooms/{roomId}",
    operationId: "makeRoom",
    security,
    middleware: signedIn,
    request: roomPath,
    responses: { 204: done, 400: invalid, 401: signedOut, 409: taken, ...anywhere },
  }),
  async (c) =>
    (await roomOf(c, c.req.valid("param").roomId).make(c.var.person))
      ? c.body(null, 204)
      : c.json(problem("taken"), 409),
);
app.openapi(
  createRoute({
    method: "put",
    path: "/v1/rooms/{roomId}/guests/{spaceId}",
    operationId: "inviteToRoom",
    description: "Invites the one this person shares the space with.",
    security,
    middleware: signedIn,
    request: { params: z.object({ roomId: RoomId, spaceId: SpaceId }), ...body(GuestInput) },
    responses: {
      204: done,
      400: invalid,
      401: signedOut,
      403: notYours,
      404: gone,
      409: full,
      ...anywhere,
    },
  }),
  async (c) => {
    const { roomId, spaceId } = c.req.valid("param");
    const people = await spaceOf(c, spaceId).people(c.var.person);
    const guest = people?.find((person: string) => person !== c.var.person);
    if (!guest || guest.startsWith("agent:")) return c.json(problem("notFound"), 404);
    const { seesAll } = c.req.valid("json");
    const invited = await roomOf(c, roomId).invite(c.var.person, guest, seesAll);
    if (invited === "notFound") return c.json(problem("notFound"), 404);
    if (invited === "notYours") return c.json(problem("notYours"), 403);
    return invited === "invited" ? c.body(null, 204) : c.json(problem("full"), 409);
  },
);
app.openapi(
  createRoute({
    method: "put",
    path: "/v1/rooms/{roomId}/me",
    operationId: "comeToRoom",
    security,
    middleware: signedIn,
    request: roomPath,
    responses: { 204: done, 400: invalid, 401: signedOut, 404: gone, ...anywhere },
  }),
  async (c) =>
    (await roomOf(c, c.req.valid("param").roomId).come(c.var.person))
      ? c.body(null, 204)
      : c.json(problem("notFound"), 404),
);
app.openapi(
  createRoute({
    method: "delete",
    path: "/v1/rooms/{roomId}/me",
    operationId: "leaveRoom",
    description: "Leaves the talk, or turns the invitation down.",
    security,
    middleware: signedIn,
    request: roomPath,
    responses: { 204: done, 400: invalid, 401: signedOut, 404: gone, ...anywhere },
  }),
  async (c) =>
    (await roomOf(c, c.req.valid("param").roomId).leave(c.var.person))
      ? c.body(null, 204)
      : c.json(problem("notFound"), 404),
);
app.openapi(
  createRoute({
    method: "post",
    path: "/v1/rooms/{roomId}/entries",
    operationId: "putInRoom",
    security,
    middleware: signedIn,
    request: { ...roomPath, ...body(EntriesInput) },
    responses: { 204: done, 400: invalid, 401: signedOut, 404: gone, 409: full, ...anywhere },
  }),
  async (c) => {
    const room = roomOf(c, c.req.valid("param").roomId);
    const put = await room.put(c.var.person, c.req.valid("json").entries);
    if (put === "notFound") return c.json(problem("notFound"), 404);
    return put === "put" ? c.body(null, 204) : c.json(problem("full"), 409);
  },
);
app.openapi(
  createRoute({
    method: "get",
    path: "/v1/rooms/{roomId}/entries",
    operationId: "readRoom",
    security,
    middleware: signedIn,
    request: { ...roomPath, query: z.object({ after: z.coerce.number().int().min(0).default(0) }) },
    responses: {
      200: {
        description: "What came after, and who is there",
        content: { "application/json": { schema: RoomRead } },
      },
      400: invalid,
      401: signedOut,
      404: gone,
      ...anywhere,
    },
  }),
  async (c) => {
    const room = roomOf(c, c.req.valid("param").roomId);
    const read = await room.read(c.var.person, c.req.valid("query").after);
    return read ? c.json(read, 200) : c.json(problem("notFound"), 404);
  },
);

// Pictures of what is shared

const OCTETS = "application/octet-stream";
const octets = { [OCTETS]: { schema: z.string().openapi({ format: "binary" }) } };
const spacePicture = { params: z.object({ spaceId: SpaceId, pictureId: PictureId }) };
const noRoom = problemResponse(
  "`full`: this person keeps 300 MiB of pictures already. `taken`: it is being deleted, and can be sent again in a minute",
);
const noPicture = problemResponse("The picture was not sent, or was deleted since");
const tooMany = problemResponse("Over 300 requests about pictures in a minute");
const withinLimit = createMiddleware<Hono>(async (c, next) =>
  (await c.env.PICTURE_CALLS.limit({ key: c.var.person })).success
    ? next()
    : c.json(problem("tooMany"), 429, { "retry-after": "60" }),
);
app.openapi(
  createRoute({
    method: "put",
    path: "/v1/pictures/{pictureId}",
    operationId: "putPicture",
    description:
      "Kept for a day, and from then on for as long as it is lent to a space. Sealed on the iPhone with a key the server never has.",
    security,
    middleware: [signedIn, withinLimit] as const,
    request: {
      params: z.object({ pictureId: PictureId }),
      body: { required: true, content: octets },
    },
    responses: { 204: done, 400: invalid, 401: signedOut, 409: noRoom, 429: tooMany, ...anywhere },
  }),
  async (c) => {
    const sealed = await c.req.arrayBuffer();
    if (c.req.header("content-type") !== OCTETS || sealed.byteLength === 0)
      return c.json(problem("invalid"), 400);
    const shelf = c.executionCtx.exports.PictureShelf.getByName(c.var.person);
    const put = await shelf.put(c.req.valid("param").pictureId, sealed);
    return put === "put" ? c.body(null, 204) : c.json(problem(put), 409);
  },
);
app.openapi(
  createRoute({
    method: "put",
    path: "/v1/spaces/{spaceId}/pictures/{pictureId}",
    operationId: "lendPicture",
    security,
    middleware: [signedIn, withinLimit] as const,
    request: spacePicture,
    responses: {
      204: done,
      400: invalid,
      401: signedOut,
      403: viewOnly,
      404: gone,
      409: noPicture,
      410: ended,
      429: tooMany,
      ...anywhere,
    },
  }),
  async (c) => {
    const { spaceId, pictureId } = c.req.valid("param");
    const lent = await spaceOf(c, spaceId).lend(c.var.person, pictureId);
    if (lent === "notFound") return c.json(problem("notFound"), 404);
    if (lent === "viewOnly") return c.json(problem("viewOnly"), 403);
    if (lent === "noPicture") return c.json(problem("noPicture"), 409);
    return lent === "lent" ? c.body(null, 204) : c.json(problem("ended"), 410);
  },
);
app.openapi(
  createRoute({
    method: "get",
    path: "/v1/spaces/{spaceId}/pictures/{pictureId}",
    operationId: "readPicture",
    security,
    middleware: [signedIn, withinLimit] as const,
    request: spacePicture,
    responses: {
      200: { description: "As it was sent", content: octets },
      400: invalid,
      401: signedOut,
      404: gone,
      429: tooMany,
      ...anywhere,
    },
  }),
  async (c) => {
    const { spaceId, pictureId } = c.req.valid("param");
    const place = await spaceOf(c, spaceId).find(c.var.person, pictureId);
    const picture = place === undefined ? null : await c.env.PICTURES.get(place);
    if (!picture) return c.json(problem("notFound"), 404);
    return new Response(picture.body, {
      headers: { "content-type": OCTETS, "cache-control": "no-store" },
    });
  },
);
app.openapi(
  createRoute({
    method: "delete",
    path: "/v1/spaces/{spaceId}/pictures/{pictureId}",
    operationId: "takePictureBack",
    description: "Deletes it, unless it is lent to another space.",
    security,
    middleware: [signedIn, withinLimit] as const,
    request: spacePicture,
    responses: {
      204: done,
      400: invalid,
      401: signedOut,
      403: viewOnly,
      404: gone,
      410: ended,
      429: tooMany,
      ...anywhere,
    },
  }),
  async (c) => {
    const { spaceId, pictureId } = c.req.valid("param");
    const took = await spaceOf(c, spaceId).takeBack(c.var.person, pictureId);
    if (took === "notFound") return c.json(problem("notFound"), 404);
    if (took === "viewOnly") return c.json(problem("viewOnly"), 403);
    return took === "done" ? c.body(null, 204) : c.json(problem("ended"), 410);
  },
);

const doorPath = { params: z.object({ doorId: z.string().regex(/^[0-9a-f]{32}$/) }) };
app.openapi(
  createRoute({
    method: "get",
    path: "/v1/agents/{doorId}",
    operationId: "seeCaller",
    security,
    middleware: signedIn,
    request: doorPath,
    responses: {
      200: {
        description: "Who asks to come in",
        content: { "application/json": { schema: Caller } },
      },
      400: invalid,
      401: signedOut,
      404: gone,
      ...anywhere,
    },
  }),
  async (c) => {
    const caller = await c.executionCtx.exports.AgentDoor.getByName(
      c.req.valid("param").doorId,
    ).caller();
    return caller ? c.json(caller, 200) : c.json(problem("notFound"), 404);
  },
);
app.openapi(
  createRoute({
    method: "put",
    path: "/v1/agents/{doorId}",
    operationId: "letIn",
    description: "The person's yes, which makes the space they leave word for the agent in.",
    security,
    middleware: signedIn,
    request: { ...doorPath, ...body(LetInInput) },
    responses: { 204: done, 400: invalid, 401: signedOut, 404: gone, 409: taken, ...anywhere },
  }),
  async (c) => {
    const { doorId } = c.req.valid("param");
    const door = c.executionCtx.exports.AgentDoor.getByName(doorId);
    const letIn = { ...c.req.valid("json"), person: c.var.person };
    const claim = await door.claim(letIn);
    if (claim === "refused") return c.json(problem("notFound"), 404);
    // Made before, the space isn't made again: the person may have ended it since.
    if (claim === "again") return c.body(null, 204);
    if (!(await spaceOf(c, letIn.space).found([c.var.person, agentAt(doorId)], { pass: doorId }))) {
      await door.unclaim();
      return c.json(problem("taken"), 409);
    }
    if (await door.ready()) return c.body(null, 204);
    await spaceOf(c, letIn.space).leave(c.var.person);
    return c.json(problem("notFound"), 404);
  },
);

app.doc31("/openapi.json", { openapi: "3.1.0", info: { title: "perula", version: "1.0.0" } });

export default withWayIn(app);
