// Airwaytracker flight alerts.
//
// Every 2 minutes: read the Bangor flight board once, check every tracked
// flight (users/{uid}/trackedFlights/{flightId}), and push a notification to
// the owner's phones when a flight departs, lands, is delayed or cancelled.
// Works when the app is closed and no Live Activity is running.
//
// Setup and deploy steps: see README.md in this folder.

const { onSchedule } = require("firebase-functions/v2/scheduler");
const logger = require("firebase-functions/logger");
const { initializeApp } = require("firebase-admin/app");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { getMessaging } = require("firebase-admin/messaging");
const board = require("./board");

initializeApp();

exports.flightAlerts = onSchedule(
  {
    schedule: "every 2 minutes",
    timeZone: "America/New_York",
    region: "us-east1",
    maxInstances: 1,
    timeoutSeconds: 90,
    memory: "256MiB",
  },
  async () => {
    const db = getFirestore();
    const now = new Date();
    const today = board.bangorDay(now);
    const yesterday = board.bangorDay(new Date(now.getTime() - 24 * 3600 * 1000));

    // Only flights for today, or last night's late ones.
    const snap = await db.collectionGroup("trackedFlights").get();
    const tracked = snap.docs.filter((doc) => {
      const day = doc.id.split("_").pop();
      return day === today || day === yesterday;
    });
    if (tracked.length === 0) return;

    let rows;
    try {
      const pages = await Promise.all(Object.values(board.BOARD_URLS).map((url) => readBoard(url, now)));
      rows = pages.flat();
    } catch (error) {
      logger.warn("Couldn't read the BGR board", error);
      return;
    }
    if (rows.length === 0) {
      logger.warn("BGR board had no flights");
      return;
    }

    for (const doc of tracked) {
      try {
        await checkFlight(db, doc, rows, now);
      } catch (error) {
        logger.error(`Alert check failed for ${doc.ref.path}`, error);
      }
    }
  }
);

async function readBoard(url, now) {
  const res = await fetch(url, {
    headers: { "User-Agent": "Mozilla/5.0 (compatible; AirwaytrackerAlerts/1.0)" },
    signal: AbortSignal.timeout(15000),
  });
  if (!res.ok) throw new Error(`BGR board answered ${res.status}`);
  const lastModified = res.headers.get("last-modified");
  const writtenAt = lastModified ? new Date(lastModified) : now;
  // Old rows would send alerts about another day's flights.
  if (board.isStale(writtenAt, now)) throw new Error(`BGR board hasn't updated since ${lastModified}`);
  const rows = board.parseBoard(await res.text(), writtenAt);
  if (!rows) throw new Error("BGR board page has changed");
  return rows;
}

async function checkFlight(db, doc, rows, now) {
  const flight = doc.data();
  const uid = doc.ref.parent.parent.id;
  const day = doc.id.split("_").pop();

  const row = board.findRow(rows, flight, day);
  if (!row) return;

  const state = board.flightState(row, flight, day, now);
  // Long over: nothing left to tell anyone.
  if (state.expected && now - state.expected > 6 * 3600 * 1000) return;

  const sent = flight.alertsSent || [];
  const lastDelay = flight.alertDelayMinutes || 0;

  // First time we see this flight and the app hasn't recorded anything yet:
  // note what's already true, without buzzing.
  if (!flight.alertsSeeded && !flight.alertsSent) {
    await doc.ref.update({
      alertsSeeded: true,
      alertsSent: FieldValue.arrayUnion(...board.currentKeys(state), "seeded"),
      alertDelayMinutes: Math.max(lastDelay, state.delayMinutes),
    });
    return;
  }

  const alerts = board.alertsToSend(state, flight, sent, lastDelay);
  if (alerts.length === 0) return;

  const userDoc = await db.collection("users").doc(uid).get();
  const tokens = (userDoc.get("fcmTokens") || []).filter(Boolean);

  for (const alert of alerts) {
    if (tokens.length > 0) {
      const badTokens = await send(tokens, doc.id, alert);
      if (badTokens.length > 0) {
        await userDoc.ref.update({ fcmTokens: FieldValue.arrayRemove(...badTokens) });
      }
    }
    logger.info(`${doc.ref.path}: ${alert.key} -> ${tokens.length} device(s)`);
  }

  const update = {
    alertsSeeded: true,
    alertsSent: FieldValue.arrayUnion(...alerts.map((a) => a.key)),
  };
  const delays = alerts.map((a) => a.delayMinutes || 0);
  if (Math.max(...delays) > 0) update.alertDelayMinutes = Math.max(lastDelay, ...delays);
  await doc.ref.update(update);
}

/** Sends one alert to every phone; returns tokens that no longer work. */
async function send(tokens, flightId, alert) {
  const response = await getMessaging().sendEachForMulticast({
    tokens,
    notification: { title: alert.title, body: alert.body },
    data: {
      flightId,
      alertKey: alert.key,
      delayMinutes: String(alert.delayMinutes || 0),
    },
    apns: {
      headers: {
        // Same id the app uses for its own alert, so they never stack.
        "apns-collapse-id": `${flightId}.${alert.key}`.slice(0, 64),
        "apns-priority": "10",
      },
      payload: { aps: { sound: "default", "thread-id": flightId } },
    },
  });

  const bad = [];
  response.responses.forEach((r, i) => {
    const code = r.error && r.error.code;
    if (code === "messaging/registration-token-not-registered" ||
        code === "messaging/invalid-registration-token") {
      bad.push(tokens[i]);
    }
  });
  return bad;
}
