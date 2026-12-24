# Logic tests

Checks the app's calculations (wind chill, ramp advisories, forecast reading)
without a Mac or an iPhone. Run `swift test` in this folder. GitHub runs them
on Linux for every change to these files.

`Sources/AppLogic` holds links to the real app files, so there is only one copy
of the code. To test another file, link it here. It must import only Foundation.
