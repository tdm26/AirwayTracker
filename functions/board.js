// Reading the Bangor (BGR) flight board and working out which alerts a
// tracked flight needs. No Firebase here, so it can be tested on its own.
//
// Mirrors the app: BangorBoard, FlightRowViewModel.dateWithTime, and FlightAlertNotifier's alert rules and wording.

// The airport website's own board: one page for arrivals, one for departures.
const BOARD_URLS = {
  arrivals: "https://aerocloud-us-fids-widgets.s3.us-east-2.amazonaws.com/bgr_arr.html",
  departures: "https://aerocloud-us-fids-widgets.s3.us-east-2.amazonaws.com/bgr_dep.html",
};
const TIME_ZONE = "America/New_York";
const DELAY_STEP_MINUTES = 15;

// ---------- Board ----------

const STALE_AFTER_MS = 2 * 3600 * 1000;
const HOUR_MS = 3600 * 1000;

function stripTags(value) {
  return value
    .replace(/<[^>]+>/g, "")
    // The page writes it without the semicolon.
    .replace(/&nbsp;?/gi, " ")
    .replace(/&amp;/g, "&")
    .replace(/\s+/g, " ")
    .trim();
}

/** "10:45 AM" -> "10:45A". */
function shortTime(text) {
  return text.toUpperCase().replace(/[\sM]/g, "");
}

/** "Delayed Until 8:29 PM" -> "8:29P", the way the app stores a changed time. */
function shortRemarks(text, isArrival) {
  const upper = text.toUpperCase();
  const found = upper.match(/\d{1,2}:\d{2}\s*[AP]M/);
  const time = found && shortTime(found[0]);
  if (upper.includes("CANCEL")) return "CANCELLED";
  const done = upper.match(/^(ARRIVED|LANDED|DEPARTED)/);
  if (done) return time ? `${done[1]} ${time}` : done[1];
  // Off a Bangor gate means it left; off another airport's means it's coming.
  if (!isArrival && (upper === "LEFT GATE" || upper === "IN FLIGHT")) return "DEPARTED";
  return time || upper;
}

/**
 * Rows from one of the board's pages, or null if it isn't a flight board:
 * { airline, flightNumber, city, time, remarks, gate, isArrival, day }.
 */
function parseBoard(html, writtenAt) {
  const isArrival = html.includes('id="arrTable"');
  if (!isArrival && !html.includes('id="depTable"')) return null;

  const rows = [];
  for (const [, rowHTML] of html.matchAll(/<tr class="row[^>]*>([\s\S]*?)<\/tr>/g)) {
    const cells = [...rowHTML.matchAll(/<td(?: id="([^"]*)")?[^>]*>([\s\S]*?)<\/td>/g)];
    if (cells.length < 6) continue;
    const text = cells.map((c) => stripTags(c[2]));
    const time = shortTime(text[1]);
    if (!/^\d{1,2}:\d{2}[AP]$/.test(time) || !text[3]) continue;
    rows.push({
      airline: cells[2][1] || "",
      flightNumber: text[3],
      city: text[0],
      time,
      remarks: shortRemarks(text[5], isArrival),
      gate: text[4] === "TBA" ? "" : text[4],
      isArrival,
    });
  }
  return addDays(rows, writtenAt);
}

/** Minutes after midnight for "10:45A". */
function minutesOf(time) {
  const [, h, m, half] = time.match(/^(\d{1,2}):(\d{2})([AP])$/);
  return (Number(h) % 12) * 60 + Number(m) + (half === "P" ? 720 : 0);
}

/**
 * The page gives times but no dates. It lists a day in time order, then the
 * next one, and can start with yesterday's leftovers, so this picks the
 * starting day that fits the times and remarks best.
 */
function addDays(rows, writtenAt) {
  let index = 0;
  let previous = 0;
  const indexes = rows.map((row) => {
    const minutes = minutesOf(row.time);
    if (minutes < previous) index += 1;
    previous = minutes;
    return index;
  });

  const [y, m, d] = bangorDay(writtenAt).split("-").map(Number);
  const dayAt = (offset) => new Date(Date.UTC(y, m - 1, d + offset)).toISOString().slice(0, 10);
  const misfit = (start) => {
    let misfits = 0;
    let hasFlightSoon = false;
    rows.forEach((row, i) => {
      const hours = (parseBoardTime(row.time, dayAt(start + indexes[i])) - writtenAt) / HOUR_MS;
      if (row.remarks === "ON TIME" ? hours < -3 : hours > 12) misfits += 1;
      if (hours > -3 && hours < 12) hasFlightSoon = true;
    });
    return misfits + (hasFlightSoon ? 0 : 1);
  };
  const start = [0, -1, 1].reduce((best, s) => (misfit(s) < misfit(best) ? s : best));
  return rows.map((row, i) => ({ ...row, day: dayAt(start + indexes[i]) }));
}

/** The pages can stop updating for days while still loading fine. */
function isStale(writtenAt, now) {
  return now - writtenAt > STALE_AFTER_MS;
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

/** The board row for a flight tracked on a Bangor day, or null. */
function findRow(rows, flight, day) {
  const sched = (flight.scheduledTime || "").trim().toUpperCase();
  const matches = rows.filter((r) =>
    r.airline === flight.airlineCode &&
    r.flightNumber.trim() === String(flight.flightNumber).trim() &&
    r.isArrival === flight.isArrival &&
    r.day === day &&
    r.time.trim().toUpperCase() === sched
  );
  // The page can list one flight twice, once without its latest news.
  return matches.find((r) => r.remarks !== "ON TIME") || matches[0] || null;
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
  BOARD_URLS,
  DELAY_STEP_MINUTES,
  parseBoard,
  isStale,
  parseBoardTime,
  bangorDay,
  findRow,
  flightState,
  alertsToSend,
  currentKeys,
};
