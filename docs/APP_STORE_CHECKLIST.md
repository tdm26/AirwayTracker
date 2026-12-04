# App Store checklist

What this update added, and the few steps only you can do before submitting.

## Already done in the app

- **Welcome screens** on first launch: what the app does, home airport, units, notifications and privacy. Notifications are now asked for here (after explaining why), not the moment the app opens. Apple prefers this.
- **Settings** (Profile > Settings): home airport, units (altitude, speed, distance, temperature), flight and emergency alerts, dark mode, METAR weather, offline data, crash reports, privacy policy, password reset, log out, delete account, version.
- **Delete Account** now deletes the account's saved data too (tracked flights, flashcards, followers, share code, profile). Apple requires this.
- **Offline**: the weather report is saved on the phone, photos and map pieces use a bigger download cache, and a "You're offline" banner shows on Home, the flight board and the map.
- **Crash reporting** with Firebase Crashlytics (off for Xcode test runs, on for TestFlight/App Store builds, and users can turn it off).
- **Privacy**: in-app privacy policy, a web copy ready to publish, Apple's privacy manifest (`PrivacyInfo.xcprivacy`), and the "uses no special encryption" flag so App Store Connect stops asking about export compliance.
- Placeholder "Activities" and "Payments" screens are hidden from App Store builds (Apple rejects unfinished pages). They still show when you run from Xcode.

## Steps for you

### 1. Publish the privacy policy (5 minutes, once)

The page is in `hosting/public/privacy.html`. It goes live at **https://airwaytracker.web.app/privacy** with Firebase Hosting:

1. Open Terminal in the project folder.
2. Run `firebase deploy --only hosting` (if it says "command not found", first run `npm install -g firebase-tools`, then `firebase login`).
3. Open the link above to check it loads.

To change the policy later, edit `docs/PRIVACY_POLICY.md`, run `python3 docs/build_privacy_policy.py`, and deploy again. That updates both the web page and the copy inside the app.

### 2. Turn on Crashlytics in Firebase (2 minutes, once)

Firebase console > your project > **Crashlytics** > click **Enable** if it asks. Then run a TestFlight build; reports show up within a few minutes of a crash.

### 3. App Store Connect > App Privacy

- **Privacy Policy URL**: `https://airwaytracker.web.app/privacy`
- **Data used to track you**: No.
- **Data linked to you** (purpose: App Functionality): Email Address, Name, User ID, Device ID (push token), Other User Content (tracked flights, flashcards).
- **Data not linked to you**: Crash Data (App Functionality), Performance Data (App Functionality, Analytics), Product Interaction (Analytics).
- Location: **not collected** (only used on the phone and sent live to fetch nearby planes, never stored).

### 4. Still open

- Restrict the Firebase API key (there's a separate thread for this).
- Add a support contact email to the App Store listing. The privacy policy points people there.
- Account deletion asks for the password. Users who forgot it can use Reset Password first.
