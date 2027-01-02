import { bindings, defineConfig, exports } from "cf/config";
import * as entrypoint from "./src/index.ts" with { type: "cf-worker" };

const MODES = ["development", "test", "staging", "production"];

/** Where a limit counts: Cloudflare takes only a whole number, and those with the same one in the account count together. */
const counter = (mode: string, nth: number) => String(51_000 + MODES.indexOf(mode) * 100 + nth);

// Each mode that is deployed is a Worker of its own, with its own Durable Objects and secrets.
export default defineConfig(({ mode = "development" }) => {
  if (!MODES.includes(mode)) throw new Error(`Unknown mode ${mode}`);
  return {
    worker: {
      name: `perula-${mode}`,
      entrypoint,
      compatibilityDate: "2026-12-17",
      // The second keeps an app's description, fetched from the address it gives, from reaching anything that isn't public.
      compatibilityFlags: ["nodejs_compat", "global_fetch_strictly_public"],
      workersDev: true,
      previewUrls: false,
      exports: {
        Assistant: exports.durableObject({ storage: "sqlite" }),
        MeetingPlace: exports.durableObject({ storage: "sqlite" }),
        SharedSpace: exports.durableObject({ storage: "sqlite" }),
        Room: exports.durableObject({ storage: "sqlite" }),
        PictureShelf: exports.durableObject({ storage: "sqlite" }),
        AgentDoor: exports.durableObject({ storage: "sqlite" }),
        AgentSafe: exports.durableObject({ storage: "sqlite" }),
      },
      env: {
        AGENT_CALLS: bindings.rateLimit({
          namespace: counter(mode, 1),
          simple: { limit: 60, period: 60 },
        }),
        // By address. A page that waits for the iPhone asks 40 times a minute.
        WAY_IN: bindings.rateLimit({
          namespace: counter(mode, 2),
          simple: { limit: 120, period: 60 },
        }),
        // By address, before a token is looked at. The agents of one company come from few addresses.
        AGENT_ADDRESS: bindings.rateLimit({
          namespace: counter(mode, 3),
          simple: { limit: 600, period: 60 },
        }),
        // By person, for pictures alone, each of which is a request that R2 may charge for.
        PICTURE_CALLS: bindings.rateLimit({
          namespace: counter(mode, 4),
          simple: { limit: 300, period: 60 },
        }),
        // Sealed on the iPhones. Nothing in it can be reached but through the Worker.
        PICTURES: bindings.r2({ name: `perula-pictures-${mode}` }),
        // Opens the pages that only a script draws.
        BROWSER: bindings.browser(),
        MODEL: bindings.text<string>("claude-haiku-5-5"),
        DAILY_LIMIT: bindings.text<string>("100"),
        // For the check after a deploy alone, which staging also uses to try changes out with the real Claude.
        CHECKER_DAILY_LIMIT: bindings.text<string>(mode === "staging" ? "300" : "100"),
        // Whether the log keeps what is said to Claude by the check after a deploy, and by whoever lets it.
        KEEPS_TALKS: bindings.text<string>(mode === "staging" ? "yes" : "no"),
        APPLE_CLIENT_ID: bindings.text<string>("com.marromugi.perula"),
        ANTHROPIC_API_KEY: bindings.secret(),
        SESSION_SECRET: bindings.secret(),
        CHECK_SECRET: bindings.secret(),
      },
      // Only what the code logs is kept. Traces record storage queries and tool calls, which hold plans, and
      // invocation logs record each request.
      observability: {
        enabled: true,
        logs: { enabled: true, invocationLogs: false },
        traces: { enabled: false },
      },
    },
  };
});
