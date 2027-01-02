/** The limits count again from zero with each minute of the clock: what has to meet one is asked within one. */
export async function withinOneMinute() {
  const left = 60_000 - (Date.now() % 60_000);
  if (left < 10_000) await new Promise((done) => setTimeout(done, left + 50));
}
