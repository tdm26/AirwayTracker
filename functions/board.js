// Reading the Bangor (BGR) flight board and working out which alerts a
// tracked flight needs. No Firebase here, so it can be tested on its own.
//
// Mirrors the app: FlightFetcher.parseHTML, FlightRowViewModel.shortAirline
// and dateWithTime, and FlightAlertNotifier's alert rules and wording.

const BOARD_URL = "https://www.alpinesystemsinc.com/remote/bgr.html";
const TIME_ZONE = "America/New_York";
const DELAY_STEP_MINUTES = 15;

// ---------- Board ----------

function stripTags(value) {
  return value
    .replace(/&nbsp;/gi, " ")
    .replace(/<[^>]+>/g, "")
    .trim();
}

/** Rows from the board: { airline, flightNumber, city, time, remarks, gate, isArrival }. */
function parseBoard(html) {
  const tables = html.match(/<TABLE[^>]*>[\s\S]*?<\/TABLE>/gi) || [];
  const relevant = tables.filter((t) => /ARRIVING|DEPARTING/i.test(t));
  const tableHTML = (relevant.length ? relevant : tables).join("\n");
  if (!tableHTML) return [];

  const rows = [];
  let isArrival = true;
  for (const rawRow of tableHTML.split(/<TR/i)) {
    const up = rawRow.toUpperCase();
    if (up.includes("ARRIVING")) isArrival = true;
    if (up.includes("DEPARTING")) isArrival = false;

    const cols = [...rawRow.matchAll(/<FONT[^>]*>([\s\S]*?)<\/FONT>/gi)].map((m) => stripTags(m[1]));
    if (cols.length < 6) continue;
    if (cols[0].toUpperCase() === "AIRLINE") continue;

    rows.push({
      airline: cols[0],
      flightNumber: cols[1],
      city: cols[2],
      time: cols[3],
      remarks: cols[4],
      gate: cols[5],
      isArrival,
    });
  }
  return rows;
}

const STALE_AFTER_MS = 2 * 3600 * 1000;
const MONTHS = ["january", "february", "march", "april", "may", "june", "july",
  "august", "september", "october", "november", "december"];

/** When the board was written ("as of Friday, December 25, 2026 at 11:09 PM"), or null. */
function boardUpdatedAt(html) {
  const m = stripTags(html).match(/([A-Za-z]+) (\d{1,2}), (\d{4}) at (\d{1,2}):(\d{2})\s*([AP])M/i);
  const month = m ? MONTHS.indexOf(m[1].toLowerCase()) + 1 : 0;
  if (!month) return null;
  const hour = (Number(m[4]) % 12) + (m[6].toUpperCase() === "P" ? 12 : 0);
  return bangorDate(`${m[3]}-${month}-${m[2]}`, hour, Number(m[5]));
}

/** The page can stop updating for days while still loading fine. */
function isStale(updatedAt, now) {
  return Boolean(updatedAt) && now - updatedAt > STALE_AFTER_MS;
}

/** Same short codes the app stores on a tracked flight ("AA", "PDT", "ENY"…). */
function shortAirline(name) {
  const upper = (name || "").toUpperCase();
  if (upper.includes("AMERICAN")) return "AA";
  if (upper.includes("PIEDMONT")) return "PDT";
  if (upper.includes("ENVOY")) return "ENY";
  if (upper.includes("DELTA")) return "DL";
  if (upper.includes("UNITED")) return "UA";
  if (upper.includes("BREEZE")) return "MX";
  return upper.slice(0, 2);
}

// ---------- Bangor time ----------

/** Minutes Bangor is offset from UTC at this instant (e.g. -300 in winter). */
function bangorOffsetMinutes(date) {
  const parts = Object.fromEntries(
    new Intl.DateTimeFormat("en-US", {
      timeZone: TIME_ZONE,
      hourCycle: "h23",
      year: "numeric", month: "2-digit", day: "2-digit",
      hour: "2-digit", minute: "2-digit", second: "2-digit",
    }).formatToParts(date).map((p) => [p.type, p.value])
  );
  const asUTC = Date.UTC(+parts.year, +parts.month - 1, +parts.day, +parts.hour, +parts.minute, +parts.second);
  return Math.round((asUTC - date.getTime()) / 60000);
}

/** A Bangor wall-clock time on a "YYYY-MM-DD" day, as a Date. */
function bangorDate(day, hour, minute) {
  const [y, m, d] = day.split("-").map(Number);
  const guess = new Date(Date.UTC(y, m - 1, d, hour, minute));
  const offset = bangorOffsetMinutes(guess);
  const result = new Date(guess.getTime() - offset * 60000);
  // Re-check across a DST change.
  const offset2 = bangorOffsetMinutes(result);
  return offset2 === offset ? result : new Date(guess.getTime() - offset2 * 60000);
}

/** Today's date in Bangor, "YYYY-MM-DD". */
function bangorDay(date) {
  return new Intl.DateTimeFormat("en-CA", { timeZone: TIME_ZONE }).format(date);
}

/**
 * Board time like "11:13P", "6:05A" or "11:45" on a Bangor day. A time with no
 * A/P takes the scheduled time's half of the day, like the app does.
 */
function parseBoardTime(text, day, scheduledText) {
  const t = (text || "").trim().toUpperCase();
  const m = t.match(/^(\d{1,2}):?(\d{2})\s*([AP])?M?$/);
  if (!m) return null;
  let hour = Number(m[1]) % 12;
  const minute = Number(m[2]);
  let half = m[3];
  if (!half && scheduledText) {
    const sched = (scheduledText || "").trim().toUpperCase().match(/([AP])M?$/);
    half = sched ? sched[1] : "P";
  }
  if (half === "P") hour += 12;
  return bangorDate(day, hour, minute);
}

function timeText(date) {
  return new Intl.DateTimeFormat("en-US", {
    timeZone: TIME_ZONE, hour: "numeric", minute: "2-digit",
  }).format(date);
}

// ---------- Alerts ----------

/** The board row for a tracked flight, or null. */
function findRow(rows, flight) {
  const sched = (flight.scheduledTime || "").trim().toUpperCase();
  const matches = rows.filter((r) =>
    shortAirline(r.airline) === flight.airlineCode &&
    r.flightNumber.trim() === String(flight.flightNumber).trim() &&
    r.isArrival === flight.isArrival &&
    r.time.trim().toUpperCase() === sched
  );
  return matches[0] || null;
}

/**
 * What the board says about a tracked flight right now:
 * { cancelled, landed, departed, delayMinutes, expected, scheduled }.
 * `day` is the flight's Bangor date ("YYYY-MM-DD", the end of its id).
 */
function flightState(row, flight, day, now) {
  const remarks = (row.remarks || "").toUpperCase();
  const scheduled = parseBoardTime(row.time, day);
  let expected = parseBoardTime(row.remarks, day, row.time);

  // A new time that crosses midnight (sched 11:30P, now 12:15A).
  if (scheduled && expected && scheduled - expected > 12 * 3600 * 1000) {
    expected = new Date(expected.getTime() + 24 * 3600 * 1000);
  }
  if (scheduled && (!expected || expected < scheduled)) expected = scheduled;

  const delayMinutes = scheduled && expected ? Math.round((expected - scheduled) / 60000) : 0;
  const cancelled = remarks.includes("CANCEL");
  const landed = flight.isArrival && (remarks.includes("LANDED") || remarks.includes("ARRIVED"));
  const departed = !flight.isArrival && !cancelled && (
    ["DEPART", "AIRBORNE", "WHEELS UP"].some((w) => remarks.includes(w)) ||
    (expected != null && now - expected > 15 * 60 * 1000)
  );

  return { cancelled, landed, departed, delayMinutes, expected, scheduled };
}

/**
 * Which alerts to send. `sent` is the list of keys already sent for this
 * flight, `lastDelay` the delay (minutes) we last told them about.
 * Returns [{ key, title, body, delayMinutes? }].
 */
function alertsToSend(state, flight, sent, lastDelay) {
  const label = `${flight.airlineCode} ${flight.flightNumber}`;
  const place = (flight.city || "").split(",")[0].trim() || "its origin";
  const out = [];
  const add = (key, title, body, extra = {}) => {
    if (!sent.includes(key)) out.push({ key, title, body, ...extra });
  };

  if (state.cancelled) {
    add("cancelled", `${label} cancelled`, flight.isArrival
      ? `The flight from ${place} won't be coming in.`
      : `The flight to ${place} won't be going out.`);
    return out;
  }
  if (state.landed) {
    add("landed", `${label} landed`, `Arrived in Bangor from ${place}.`);
    return out;
  }
  if (state.departed) {
    add("tookOff", `${label} departed`, `Left Bangor for ${place}.`);
    return out;
  }
  if (state.delayMinutes >= DELAY_STEP_MINUTES && state.delayMinutes >= lastDelay + DELAY_STEP_MINUTES) {
    const verb = flight.isArrival ? "Now due" : "Now leaving";
    add(`delay${state.delayMinutes}`, `${label} delayed ${durationText(state.delayMinutes)}`,
      `${verb} around ${timeText(state.expected)}.`, { delayMinutes: state.delayMinutes });
  }
  return out;
}

/** Every key that's already true, for recording a newly tracked flight quietly. */
function currentKeys(state) {
  const keys = [];
  if (state.cancelled) keys.push("cancelled");
  if (state.landed) keys.push("landed", "tookOff");
  if (state.departed) keys.push("tookOff");
  if (state.delayMinutes >= DELAY_STEP_MINUTES) keys.push(`delay${state.delayMinutes}`);
  return keys;
}

function durationText(minutes) {
  if (minutes < 60) return `${minutes} min`;
  const h = Math.floor(minutes / 60);
  const m = minutes % 60;
  return m === 0 ? `${h} hr` : `${h} hr ${m} min`;
}

module.exports = {
  BOARD_URL,
  DELAY_STEP_MINUTES,
  parseBoard,
  boardUpdatedAt,
  isStale,
  shortAirline,
  parseBoardTime,
  bangorDay,
  findRow,
  flightState,
  alertsToSend,
  currentKeys,
};
