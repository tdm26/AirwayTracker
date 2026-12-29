const test = require("node:test");
const assert = require("node:assert");
const b = require("./board");

const html = `<html><TABLE><TR><TD><FONT>ARRIVING FLIGHTS</FONT></TD></TR>
<TR><TD><FONT>Airline</FONT></TD><TD><FONT>Flight</FONT></TD><TD><FONT>City</FONT></TD><TD><FONT>Time</FONT></TD><TD><FONT>Remarks</FONT></TD><TD><FONT>Bag</FONT></TD></TR>
<TR><TD><FONT>American</FONT></TD><TD><FONT>5891</FONT></TD><TD><FONT>Philadelphia, PA</FONT></TD><TD><FONT>11:13P</FONT></TD><TD><FONT>11:58P</FONT></TD><TD><FONT>2</FONT></TD></TR>
<TR><TD><FONT>Piedmont</FONT></TD><TD><FONT>5026</FONT></TD><TD><FONT>Charlotte, NC</FONT></TD><TD><FONT>2:10P</FONT></TD><TD><FONT><b>LANDED</b></FONT></TD><TD><FONT>3</FONT></TD></TR>
</TABLE><TABLE><TR><TD><FONT>DEPARTING FLIGHTS</FONT></TD></TR>
<TR><TD><FONT>American</FONT></TD><TD><FONT>5892</FONT></TD><TD><FONT>Philadelphia, PA</FONT></TD><TD><FONT>6:05A</FONT></TD><TD><FONT>CANCELLED</FONT></TD><TD><FONT>5</FONT></TD></TR>
<TR><TD><FONT>American</FONT></TD><TD><FONT>5900</FONT></TD><TD><FONT>Washington, DC</FONT></TD><TD><FONT>11:30P</FONT></TD><TD><FONT>12:15A</FONT></TD><TD><FONT>4</FONT></TD></TR>
</TABLE></html>`;

test("parses rows and sections", () => {
  const rows = b.parseBoard(html);
  assert.strictEqual(rows.length, 4);
  assert.deepStrictEqual(rows.map((r) => r.isArrival), [true, true, false, false]);
  assert.strictEqual(rows[1].remarks, "LANDED");
});

test("Bangor times handle EST and EDT", () => {
  assert.strictEqual(b.parseBoardTime("11:13P", "2026-12-03").toISOString(), "2026-12-04T04:13:00.000Z");
  assert.strictEqual(b.parseBoardTime("6:05A", "2026-07-03").toISOString(), "2026-07-03T10:05:00.000Z");
});

test("delay alert, then only again when it grows 15 min", () => {
  const rows = b.parseBoard(html);
  const flight = { airlineCode: "AA", flightNumber: "5891", isArrival: true, scheduledTime: "11:13P", city: "Philadelphia, PA" };
  const row = b.findRow(rows, flight);
  const state = b.flightState(row, flight, "2026-12-03", new Date("2026-12-03T20:00:00Z"));
  assert.strictEqual(state.delayMinutes, 45);
  const alerts = b.alertsToSend(state, flight, [], 0);
  assert.strictEqual(alerts.length, 1);
  assert.strictEqual(alerts[0].title, "AA 5891 delayed 45 min");
  assert.strictEqual(alerts[0].body, "Now due around 11:58 PM.");
  assert.strictEqual(b.alertsToSend(state, flight, ["delay45"], 45).length, 0);
  assert.strictEqual(b.alertsToSend(state, flight, ["delay35"], 35).length, 0);
});

test("delay across midnight", () => {
  const rows = b.parseBoard(html);
  const flight = { airlineCode: "AA", flightNumber: "5900", isArrival: false, scheduledTime: "11:30P", city: "Washington, DC" };
  const state = b.flightState(b.findRow(rows, flight), flight, "2026-12-03", new Date("2026-12-03T20:00:00Z"));
  assert.strictEqual(state.delayMinutes, 45);
  assert.strictEqual(state.departed, false);
});

test("landed and cancelled", () => {
  const rows = b.parseBoard(html);
  const arr = { airlineCode: "PDT", flightNumber: "5026", isArrival: true, scheduledTime: "2:10P", city: "Charlotte, NC" };
  const s1 = b.flightState(b.findRow(rows, arr), arr, "2026-12-03", new Date());
  assert.deepStrictEqual(b.alertsToSend(s1, arr, [], 0).map((a) => a.title), ["PDT 5026 landed"]);
  const dep = { airlineCode: "AA", flightNumber: "5892", isArrival: false, scheduledTime: "6:05A", city: "Philadelphia, PA" };
  const s2 = b.flightState(b.findRow(rows, dep), dep, "2026-12-03", new Date());
  assert.deepStrictEqual(b.alertsToSend(s2, dep, [], 0).map((a) => a.key), ["cancelled"]);
  assert.deepStrictEqual(b.alertsToSend(s2, dep, ["cancelled"], 0), []);
});

test("departure counts as gone 15 min after its time", () => {
  const rows = b.parseBoard(html);
  const dep = { airlineCode: "AA", flightNumber: "5900", isArrival: false, scheduledTime: "11:30P", city: "Washington, DC" };
  const s = b.flightState(b.findRow(rows, dep), dep, "2026-12-03", new Date("2026-12-04T05:31:00Z"));
  assert.strictEqual(s.departed, true);
  assert.strictEqual(b.alertsToSend(s, dep, [], 45)[0].title, "AA 5900 departed");
});

test("notices a board that stopped updating", () => {
  const at = b.boardUpdatedAt("<b>Bangor International Airport as of Friday, December 25, 2026 at 11:09&nbsp;PM</b>");
  assert.strictEqual(at.toISOString(), "2026-12-26T04:09:00.000Z");
  assert.strictEqual(b.isStale(at, new Date("2026-12-26T04:30:00Z")), false);
  assert.strictEqual(b.isStale(at, new Date("2026-12-29T15:00:00Z")), true);
  assert.strictEqual(b.boardUpdatedAt(html), null);
  assert.strictEqual(b.isStale(null, new Date()), false);
});
