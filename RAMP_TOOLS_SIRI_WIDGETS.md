# Ramp tools, Siri and widgets

Everything here is free. It runs on the phone, saves to the phone (the shared
App Group), and needs no new paid service, server or entitlement.

## My Shift (Home → My Shift)

- Set your hours (Bangor time, overnight shifts work) and, if you like, your gates.
- The list shows only the arrivals landing in your shift, plus any flight you're
  tracking. Arrivals up to 30 minutes before your start are included.
- Each arrival shows its stage, a countdown to touchdown and then to the gate,
  the gate, and the aircraft type. The next one is outlined.
- Once a flight is on final, landed or taxiing, an **On block · start turn**
  button starts that gate's turnaround timer.

- **Ramp conditions** at the top: National Weather Service warnings, wind chill, wind,
  ice and lightning from the airport report, and the forecast for your shift.
  You get one notification per warning that touches your shift (switch in Shift settings).

## Turnarounds (Home → Turnarounds)

- One timer per gate: **On block** when the aircraft parks, **Off block** at pushback.
- Shows elapsed time against your target (default 40 minutes; change it at the top),
  turning orange at 80% and red when over.
- Picks up the next departure out of the same gate and shows the time left before it's due.
- Tap the checklist on a running turn to tick off steps, count bags and add a note.
- Change the on-block time if you forgot to tap it, or cancel a turn.
- Today's finished turns are listed with their time and how far over/under target.

## Siri and Shortcuts

No setup. Say "Hey Siri" and then:

| Say | What happens |
| --- | --- |
| "When does AA 4420 land in Airwaytracker?" | Landing time, minutes to go, and the gate |
| "Next arrival in Airwaytracker" | The next flight landing at BGR |
| "What's on my shift in Airwaytracker?" | Arrivals left on your shift and the next one |
| "Ramp conditions in Airwaytracker" | Weather warnings, temperature and what to watch out for |
| "On block in Airwaytracker" | Asks which gate, then starts the turn |
| "Off block in Airwaytracker" | Ends the running turn and says how long it took |

They also appear in the Shortcuts app, so you can put them on the Action button
or a Home Screen shortcut. Siri learns today's flight numbers each time the board
loads in the app.

## Widgets

**Next arrival** (existing) now also comes in the two small Lock Screen sizes:
a ring that empties as the flight gets closer, and a one-line version above the clock.
In StandBy (phone on its side while charging) the countdown is shown large.

**Ramp** (new): Home Screen small, and all three Lock Screen sizes.
- While a turn is running: the gate, a live timer, and an **Off block** button
  that ends the turn without opening the app.
- Otherwise: the next arrival on your shift, with a countdown and gate.
- Works in StandBy with a larger timer.

## Files

- `Shared/RampShared.swift` – turnaround and shift data (app + widget extension)
- `Shared/RampWidgetIntents.swift` – the widget's Off block button (app + widget extension)
- `Airwaytracker/RampTools/` – My Shift, Turnarounds, Siri intents
- `FlightLiveActivityExtension/RampWidget.swift` – the Ramp widget
