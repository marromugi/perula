import { runInDurableObject } from "cloudflare:test";
import { exports } from "cloudflare:workers";
import { expect, it } from "vitest";
import { Allowance } from "../src/assistant/allowance";
import { momentIn } from "../src/clock";

const NOON = new Date("2026-12-22T03:00:00Z");
const hours = (count: number) => new Date(NOON.getTime() + count * 60 * 60 * 1000);

function withAllowance(
  limit: number,
  check: (take: (timeZone: string, now: Date) => boolean) => void,
): Promise<void> {
  return runInDurableObject(exports.Assistant.getByName(crypto.randomUUID()), (_, { storage }) => {
    const allowance = new Allowance(storage.sql, limit);
    check((timeZone, now) => allowance.take(crypto.randomUUID(), timeZone, now));
  });
}

it("starts again at midnight where the person is", () =>
  withAllowance(1, (take) => {
    expect(take("Asia/Tokyo", NOON)).toBe(true);
    expect(take("Asia/Tokyo", hours(11.99))).toBe(false);
    expect(take("Asia/Tokyo", hours(12))).toBe(true);
  }));

it("gives nothing more for moving between time zones", () =>
  withAllowance(1, (take) => {
    expect(take("Asia/Tokyo", NOON)).toBe(true);
    expect(take("Pacific/Pago_Pago", NOON)).toBe(false);
    expect(take("Pacific/Kiritimati", NOON)).toBe(false);
  }));

it("starts again at the next midnight of a person who went west", () =>
  withAllowance(1, (take) => {
    expect(take("Asia/Tokyo", new Date("2026-12-23T01:00:00Z"))).toBe(true);
    expect(take("America/Los_Angeles", new Date("2026-12-23T07:59:00Z"))).toBe(false);
    expect(take("America/Los_Angeles", new Date("2026-12-23T08:01:00Z"))).toBe(true);
    expect(take("America/Los_Angeles", new Date("2026-12-24T07:59:00Z"))).toBe(false);
  }));

it("gives two days' messages at most in 24 hours to one who keeps naming other time zones", () =>
  withAllowance(3, (take) => {
    const zones = Array.from(
      { length: 24 },
      (_, hour) => `Etc/GMT${hour < 12 ? "+" : "-"}${hour < 12 ? hour : hour - 12}`,
    );
    const allowed = Array.from(
      { length: 24 },
      (_, hour) => zones.filter((zone) => take(zone, hours(hour))).length,
    );
    expect(allowed.reduce((sum, count) => sum + count, 0)).toBe(6);
  }));

it("lets nothing through when the limit is 0", () =>
  withAllowance(0, (take) => {
    expect(take("Asia/Tokyo", NOON)).toBe(false);
  }));

it.each([Number("many"), -1, 1.5])("refuses %s as a limit", async (limit) => {
  await expect(withAllowance(limit, () => undefined)).rejects.toThrow("DAILY_LIMIT");
});

it("writes a moment as it is read in the time zone", () => {
  expect(momentIn("Asia/Tokyo", NOON)).toBe(
    "2026-12-22T12:00:00+09:00, Tuesday, Asia/Tokyo; tomorrow is Wednesday, 2026-12-23",
  );
  expect(momentIn("America/St_Johns", NOON)).toBe(
    "2026-12-21T23:30:00-03:30, Monday, America/St_Johns; tomorrow is Tuesday, 2026-12-22",
  );
  // The night the clocks go forward in New York, a day of 23 hours, and the last day of a year.
  expect(momentIn("America/New_York", new Date("2027-03-14T04:30:00Z"))).toContain(
    "tomorrow is Sunday, 2027-03-14",
  );
  expect(momentIn("Asia/Tokyo", new Date("2026-12-31T03:00:00Z"))).toContain(
    "tomorrow is Friday, 2027-01-01",
  );
  expect(momentIn("UTC", new Date("2026-12-22T00:00:05Z"))).toBe(
    "2026-12-22T00:00:05+00:00, Tuesday, UTC; tomorrow is Wednesday, 2026-12-23",
  );
});
