type Days = { starts: string | null; ends: string | null };
/** A day as it was written: the hour goes up to 29 for a night out, and the year may be missing. */
type Written = { year?: number; monthAndDay: string; minutes: number | null };
/** Midnight of the day, and how far into it. More than a day in is the day after. */
type Known = { day: number; minutes: number | null };

const DAY = /^(?:(\d{4})-)?(\d\d-\d\d)(?:T(\d\d):([0-5]\d))?$/;
const MINUTE = 60 * 1000;
const ONE_DAY = 24 * 60 * MINUTE;
/** How many days after its day an event is still taken to have just been, rather than to come next year. */
const JUST_BEEN = 60;

/** The days in the form the iPhone reads, with the year each most likely means when none was written. */
export function daysOf({ starts, ends }: Days, today: string, justBeen = JUST_BEEN): Days {
  const recent = Date.parse(today) - justBeen * ONE_DAY;
  const [start, end] = [read(starts), read(ends)];
  const known = start?.year ? dayFrom(start, 0) : null;
  const last = end && dayFrom(end, known?.day ?? recent);
  // It began before it ends, which may be in the year before.
  const first = known ?? (start && dayFrom(start, last ? last.day - 364 * ONE_DAY : recent));
  if (!first || !last) return { starts: first && say(first), ends: last && say(last) };
  if (first.day > last.day) return { starts: null, ends: say(last) };
  return { starts: say(first), ends: say(endOfNight(first, last)) };
}

/** From 22:00 to 2:00 on one day ends on the day after. An end that would still come before the start loses its time. */
function endOfNight(first: Known, last: Known): Known {
  if (first.minutes === null) return last;
  const startDay = first.day + Math.floor(first.minutes / (24 * 60)) * ONE_DAY;
  if (last.minutes === null) return { day: Math.max(last.day, startDay), minutes: null };
  const isNextDay = first.day === last.day && last.minutes < first.minutes;
  const end = { day: isNextDay ? last.day + ONE_DAY : last.day, minutes: last.minutes };
  const isLater = end.day + end.minutes * MINUTE >= first.day + first.minutes * MINUTE;
  return isLater ? end : { day: startDay, minutes: null };
}

function read(text: string | null): Written | null {
  const parts = text?.match(DAY);
  if (!parts) return null;
  const [, year, monthAndDay = "", hour, minute] = parts;
  const minutes =
    hour === undefined || Number(hour) >= 30 ? null : Number(hour) * 60 + Number(minute);
  return { ...(year && { year: Number(year) }), monthAndDay, minutes };
}

/** The first such day from the given moment on, or the very day when its year is written. Null for what is no day. */
function dayFrom({ year, monthAndDay, minutes }: Written, from: number): Known | null {
  const first = new Date(from).getUTCFullYear();
  // Eight years hold a 29 February.
  const years =
    year === undefined ? Array.from({ length: 9 }, (_, after) => first + after) : [year];
  for (const each of years) {
    const text = `${String(each).padStart(4, "0")}-${monthAndDay}`;
    const day = Date.parse(text);
    if (isDay(text) && (year !== undefined || day >= from)) return { day, minutes };
  }
  return null;
}

function say({ day, minutes }: Known): string {
  return new Date(day + (minutes ?? 0) * MINUTE).toISOString().slice(0, minutes === null ? 10 : 16);
}

function isDay(text: string): boolean {
  const moment = Date.parse(text);
  return !Number.isNaN(moment) && new Date(moment).toISOString().startsWith(text);
}
