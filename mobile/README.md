# Pathshala Android app (Sakha recorder)

A thin Android shell around the Pathshala page (`../index.html`) plus one native
piece: a background recorder that keeps recording a class with the screen locked.

- `android/app/src/main/java/com/agentedge/pathshala/SakhaRecorderService.java` records
  16 kHz mono AAC in one-minute files under the app's private storage.
- `SakhaRecorderPlugin.java` lets the Sakha tab start/stop the recorder and read the files.
- The Sakha tab uploads each file to the private `sakha-audio` bucket and deletes it from
  the phone once the server has it.

Build: GitHub Actions workflow "Android test build" (`.github/workflows/android-test-build.yml`).
It copies `index.html` into the app, builds a debug APK and attaches it to a pre-release.

The page is bundled into the app, so a change to `index.html` needs a new app build.
iPhone is not built yet: it needs an Apple Developer account.
