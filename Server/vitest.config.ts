import { cloudflareTest } from "@cloudflare/vitest-plugin";
import { defineConfig } from "vitest/config";
import { outside } from "./test/outside.ts";

/** The iPhone runs these as they are, and the Worker, which can't run code it is given, never does. */
const ON_THE_PHONE = ["test/cards.test.ts", "test/desk.test.ts", "test/screens.test.ts"];

export default defineConfig({
  test: {
    projects: [
      { test: { name: "phone", environment: "node", include: ON_THE_PHONE } },
      {
        plugins: [
          cloudflareTest({
            config: true,
            remoteBindings: false,
            miniflare: {
              bindings: {
                ANTHROPIC_API_KEY: "test-key",
                TAVILY_API_KEY: "test-search",
                SESSION_SECRET: "test-session-secret",
                CHECK_SECRET: "test-check-secret",
                DAILY_LIMIT: "3",
                CHECKER_DAILY_LIMIT: "4",
                MODEL: "claude-haiku-5-5",
                KEEPS_TALKS: "yes",
              },
              outboundService: async (request: Request) => outside(request),
            },
          }),
        ],
        // The first request of a file waits for the model's code to be transformed.
        test: {
          name: "worker",
          testTimeout: 20_000,
          include: ["test/**/*.test.ts"],
          exclude: ON_THE_PHONE,
        },
      },
    ],
  },
});
