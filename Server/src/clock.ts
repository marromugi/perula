function reader(
  timeZone: string,
  options: Intl.DateTimeFormatOptions,
): (at: Date) => Map<string, string> {
  const format = new Intl.DateTimeFormat("en-US", { timeZone, hourCycle: "h23", ...options });
  return (at) => new Map(format.formatToParts(at).map(({ type, value }) => [type, value]));
}

/** Tells the date of a moment in a time zone, such as 2026-12-22. */
export function daysIn(timeZone: string): (at: Date) => string {
  const read = reader(timeZone, { year: "numeric", month: "2-digit", day: "2-digit" });
  return (at) => {
    const date = read(at);
    return `${date.get("year")}-${date.get("month")}-${date.get("day")}`;
  };
}

/**
 * The moment as a person in the time zone reads it, with the day after it, such as
 * "2026-12-22T14:00:00+09:00, Tuesday, Asia/Tokyo; tomorrow is Wednesday, 2026-12-23".
 */
export function momentIn(timeZone: string, at: Date): string {
  const clock = reader(timeZone, {
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    weekday: "long",
    timeZoneName: "longOffset",
  })(at);
  const offset = clock.get("timeZoneName")?.replace("GMT", "") || "+00:00";
  const time = `${clock.get("hour")}:${clock.get("minute")}:${clock.get("second")}`;
  const today = daysIn(timeZone)(at);
  // Counted on the calendar, not in hours: a day can last 23 or 25 of them.
  const next = new Date(`${today}T00:00:00Z`);
  next.setUTCDate(next.getUTCDate() + 1);
  const weekday = reader("UTC", { weekday: "long" })(next).get("weekday");
  const tomorrow = `${weekday}, ${daysIn("UTC")(next)}`;
  return `${today}T${time}${offset}, ${clock.get("weekday")}, ${timeZone}; tomorrow is ${tomorrow}`;
}
