# Flight alerts server

The app already sends takeoff / landing / delay / cancel notifications on its own,
but only while it's open or was just used. iOS doesn't let an app keep checking
flights in the background for hours. This small server sends the same alerts as
push notifications, so they arrive when the app is closed and no Live Activity
is running.

What it does, every 2 minutes:

1. Looks for tracked flights (`users/{uid}/trackedFlights/*`, the same records
   the Shared Flights screen uses). If there are none, it stops there.
2. Reads the Bangor flight board once (the same page the app reads).
3. For each tracked flight, sends a push to its owner's phones when the board
   shows that the flight **departed**, **landed**, was **delayed** (15 min or more, and again
   each time it slips another 15 min) or was **cancelled**. It sends each alert once.

The app saves each phone's push token on the signed-in account
(`users/{uid}.fcmTokens`). Alerts reach phones that are signed in.

## One-time setup

You can do all of these steps from Windows except step 1, which needs Xcode on a Mac.

1. **Xcode, Push Notifications capability.** Open the project, select the
   *Airwaytracker* target, then *Signing & Capabilities*, then **+ Capability**, then **Push Notifications**.
   (Background Modes, Remote notifications is already on.)
2. **APNs key.** At developer.apple.com, go to *Certificates, IDs & Profiles*, then *Keys*, then **+**,
   tick *Apple Push Notifications service (APNs)* and download the `.p8` file.
   Write down the Key ID and your Team ID.
3. **Give the key to Firebase.** In the Firebase console, open the gear icon, then *Project settings*,
   then *Cloud Messaging*, then *Apple app configuration*, and upload the `.p8` with its Key ID and Team ID.
4. **Blaze plan.** Scheduled functions need the pay-as-you-go plan
   (Firebase console, then *Upgrade*). At this size it stays inside the free allowance:
   about 21,600 runs a month against 2 million free, and 1 scheduler job against 3 free.
   Setting a budget alert of a few dollars is a good idea anyway.

## Deploy

Install Node.js 22 and the Firebase CLI once:

```
npm install -g firebase-tools
firebase login
```

Then, from the repository folder:

```
firebase use --add          # pick your Airwaytracker Firebase project
cd functions
npm install
npm test                    # checks the board reading and alert rules
firebase deploy --only functions
```

## Check it's working

- Track a flight in the app, then close the app.
- `firebase functions:log` shows a line such as
  `users/.../trackedFlights/AA5891_2026-12-03: delay45 -> 1 device(s)` when it sends.
- `0 device(s)` means the phone has no push token saved. Open the app while signed in,
  and check steps 1 to 3 above.

## Notes

- Takeoff alerts for **arrivals** (wheels up at the origin) come from live radar,
  so only the app sends those while it's open. The board only says when a flight landed.
- If the app already sent an alert, it records that on the flight
  (`alertsSent`), so the server doesn't send it again. Both use the same
  notification id, so a duplicate replaces the first alert instead of stacking.
- To stop the server: `firebase functions:delete flightAlerts --region us-east1`.
