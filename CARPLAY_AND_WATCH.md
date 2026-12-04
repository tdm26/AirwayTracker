# Apple Watch and CarPlay

Both show the same list: flights you're tracking, flights your friends are
tracking, and your favorites (with today's status). The iPhone app builds the
list from your synced data and hands it over, so neither needs its own sign-in.

## Apple Watch

The Watch app is the **AirwaytrackerWatch** target. It is already set up to
install together with the iPhone app.

1. Open `Airwaytracker.xcodeproj` in Xcode.
2. If Xcode asks to download the watchOS platform, click **Get**
   (or Xcode > Settings > Components > watchOS).
3. Pick the **Airwaytracker** scheme and your iPhone, then Run. If your
   Apple Watch is paired, the Watch app installs with it (it can take a few
   minutes the first time; look in the Watch app on the iPhone under
   "Available apps" if it doesn't appear).
4. To try it in the simulator, pick the **AirwaytrackerWatch** scheme and a
   paired Apple Watch simulator.

The first time, Xcode creates the Watch app's App ID
(`com.DataoWave.Airwaytracker.watchkitapp`) for you through automatic signing.

What it shows: flight number, route, status with a progress bar, ETA, gate,
aircraft and tail. Pull the refresh button to ask the phone for the newest
data; with the phone out of range it shows the last list it got.

## CarPlay

The code is in `Airwaytracker/WatchAndCarPlay/CarPlaySceneDelegate.swift` and
the CarPlay scene is declared in `Airwaytracker/Info.plist`. **It stays
switched off until Apple approves a CarPlay entitlement** for your developer
account. Without it, the app works exactly as before and simply doesn't appear
in CarPlay.

How to ask Apple:

1. Go to <https://developer.apple.com/contact/carplay/> while signed in to your
   developer account.
2. Choose the **Driving Task** category and describe the app (for example:
   "Shows ramp agents and travelers the status, gate and ETA of the flights
   they are tracking while they drive to the airport").
3. Apple decides which apps qualify. Flight status isn't one of the categories
   Apple names, so they may say no. If that happens, nothing else in the app is
   affected.

If Apple approves:

1. In the developer portal, open the App ID `com.DataoWave.Airwaytracker`,
   turn on the CarPlay capability Apple gave you, and regenerate the
   provisioning profile (automatic signing does this for you).
2. Add this to `Airwaytracker/Airwaytracker.entitlements`:

   ```xml
   <key>com.apple.developer.carplay-driving-task</key>
   <true/>
   ```

3. Build and run, then test with Xcode's CarPlay Simulator
   (Xcode > Open Developer Tool > Simulator, then I/O > External Displays > CarPlay).

Do **not** add that entitlement line before Apple approves it: signing will fail.
