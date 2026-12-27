import { cloudflareTest } from "@cloudflare/vitest-plugin";
import { defineConfig } from "vitest/config";
import { outside } from "./test/outside.ts";

export default defineConfig({
  plugins: [
    cloudflareTest({
      config: true,
      remoteBindings: false,
      miniflare: {
        bindings: {
          ANTHROPIC_API_KEY: "test-key",
          SESSION_SECRET: "test-session-secret",
          CHECK_SECRET: "test-check-secret",
          DAILY_LIMIT: "3",
          CHECKER_DAILY_LIMIT: "4",
          MODEL: "claude-haiku-5-5",
        },
        outboundService: async (request: Request) => outside(request),
      },
    }),
  ],
  // The first request of a file waits for the model's code to be transformed.
  test: { testTimeout: 20_000, include: ["test/**/*.test.ts"] },
});
