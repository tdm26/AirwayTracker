const test = require("node:test");
const assert = require("node:assert");
const b = require("./board");

// Markup from the airport's pages on January 1, 2027.
const page = (table, rows) => `<table id="${table}"><tr class="headerRow"><th>Time</th></tr>` + rows.map(([time, number, remark, gate = "2"]) =>
  `<tr class="rowOdd" tabindex="0">
    <td id="PHL" class="col1" tabindex="0" onclick="setCityFilter('PHL', 'Philadelphia Intl'); applyFilters()">Philadelphia Intl</td>
    <td class="col2"> ${time}</td>
    <td id="AA" class="col3" tabindex="0"><object data="AA_white.png"><img src="AA_white.png" alt="AA logo"></object></td>
    <td class="col4">${number}</td>
    <td class="claim col5">${gate}</td>
    <td class="col6"><div class="onTime">${remark}</div></td>
  </tr>`).join("") + "</table>";

const writtenAt = new Date("2026-12-03T10:30:00Z"); // 5:30 AM in Bangor
const day = "2026-12-03";
const rows = [
  ...b.parseBoard(page("arrTable", [["2:10 PM", "5026", "Arrived At 2:02&nbspPM"], ["11:13 PM", "5891", "Delayed Until 11:58&nbspPM"]]), writtenAt),
  ...b.parseBoard(page("depTable", [["6:05 AM", "5892", "Cancelled"], ["11:30 PM", "5900", "Delayed Until 12:15&nbspAM", "TBA"]]), writtenAt),
];

test("parses rows", () => {
  assert.deepStrictEqual(rows.map((r) => r.isArrival), [true, true, false, false]);
  assert.deepStrictEqual(rows.map((r) => r.remarks), ["ARRIVED 2:02P", "11:58P", "CANCELLED", "12:15A"]);
  assert.deepStrictEqual(rows[0], {
    airline: "AA", flightNumber: "5026", city: "Philadelphia Intl", time: "2:10P",
    remarks: "ARRIVED 2:02P", gate: "2", isArrival: true, day,
  });
  assert.strictEqual(rows[3].gate, "");
  assert.strictEqual(b.parseBoard("<html>Access Denied</html>", writtenAt), null);
});

test("works out the day", () => {
  const days = (list, at) => b.parseBoard(page("arrTable", list), new Date(at)).map((r) => r.day.slice(-2));
  assert.deepStrictEqual(days([["10:00 AM", "1", "On Time"], ["5:51 PM", "2", "On Time"], ["6:00 AM", "3", "On Time"]], "2027-01-01T14:44:00Z"), ["01", "01", "02"]);
  assert.deepStrictEqual(days([["6:00 AM", "1", "On Time"]], "2027-01-02T04:40:00Z"), ["02"]);
  assert.deepStrictEqual(days([["11:25 PM", "1", "Delayed Until 1:05 AM"], ["6:00 AM", "2", "On Time"]], "2027-01-02T05:30:00Z"), ["01", "02"]);
});

test("finds the flight on its own day", () => {
  const list = b.parseBoard(page("depTable", [["6:00 AM", "1", "On Time"], ["10:00 AM", "2", "On Time"], ["6:00 AM", "1", "Cancelled"]]), new Date("2027-01-01T10:45:00Z"));
  const flight = { airlineCode: "AA", flightNumber: "1", isArrival: false, scheduledTime: "6:00A" };
  assert.strictEqual(b.findRow(list, flight, "2027-01-01").remarks, "ON TIME");
  assert.strictEqual(b.findRow(list, flight, "2027-01-02").remarks, "CANCELLED");
  assert.strictEqual(b.findRow(list, flight, "2026-12-31"), null);
});

test("Bangor times handle EST and EDT", () => {
  assert.strictEqual(b.parseBoardTime("11:13P", "2026-12-03").toISOString(), "2026-12-04T04:13:00.000Z");
  assert.strictEqual(b.parseBoardTime("6:05A", "2026-07-03").toISOString(), "2026-07-03T10:05:00.000Z");
});

test("delay alert, then only again when it grows 15 min", () => {
  const flight = { airlineCode: "AA", flightNumber: "5891", isArrival: true, scheduledTime: "11:13P", city: "Philadelphia, PA" };
  const row = b.findRow(rows, flight, day);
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
  const flight = { airlineCode: "AA", flightNumber: "5900", isArrival: false, scheduledTime: "11:30P", city: "Washington, DC" };
  const state = b.flightState(b.findRow(rows, flight, day), flight, "2026-12-03", new Date("2026-12-03T20:00:00Z"));
  assert.strictEqual(state.delayMinutes, 45);
  assert.strictEqual(state.departed, false);
});

test("landed and cancelled", () => {
  const arr = { airlineCode: "AA", flightNumber: "5026", isArrival: true, scheduledTime: "2:10P", city: "Charlotte, NC" };
  const s1 = b.flightState(b.findRow(rows, arr, day), arr, "2026-12-03", new Date());
  assert.deepStrictEqual(b.alertsToSend(s1, arr, [], 0).map((a) => a.title), ["AA 5026 landed"]);
  const dep = { airlineCode: "AA", flightNumber: "5892", isArrival: false, scheduledTime: "6:05A", city: "Philadelphia, PA" };
  const s2 = b.flightState(b.findRow(rows, dep, day), dep, "2026-12-03", new Date());
  assert.deepStrictEqual(b.alertsToSend(s2, dep, [], 0).map((a) => a.key), ["cancelled"]);
  assert.deepStrictEqual(b.alertsToSend(s2, dep, ["cancelled"], 0), []);
});

test("departure counts as gone 15 min after its time", () => {
  const dep = { airlineCode: "AA", flightNumber: "5900", isArrival: false, scheduledTime: "11:30P", city: "Washington, DC" };
  const s = b.flightState(b.findRow(rows, dep, day), dep, "2026-12-03", new Date("2026-12-04T05:31:00Z"));
  assert.strictEqual(s.departed, true);
  assert.strictEqual(b.alertsToSend(s, dep, [], 45)[0].title, "AA 5900 departed");
});

test("notices a board that stopped updating", () => {
  assert.strictEqual(b.isStale(writtenAt, new Date("2026-12-03T10:50:00Z")), false);
  assert.strictEqual(b.isStale(writtenAt, new Date("2026-12-03T13:30:00Z")), true);
});
