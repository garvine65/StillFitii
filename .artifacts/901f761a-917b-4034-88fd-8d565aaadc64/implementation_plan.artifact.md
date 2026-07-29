# Fix Flutter Build Hang due to Redundant Node Server Startup

The `flutter build` process is hanging because the Android Gradle configuration is attempting to start the Node.js backend server as a pre-build step. Since the server is a long-running process, Gradle waits for it to finish, causing the build to stall indefinitely. Additionally, this server is already being started by your `run.ps1` script, making the Gradle task redundant and prone to port conflicts.

## User Review Required

> [!IMPORTANT]
> I will be removing the automatic server startup from the Android build configuration. You should continue to use `run.ps1` to start both the server and the app, or start the server manually using `node server.js` before running the app.

## Proposed Changes

### [StillFitii Mobile (Android)]

#### [MODIFY] [build.gradle.kts](file:///C:/Users/olwal/Desktop/StillFitii/StillFitii/mobile/android/app/build.gradle.kts)
- Remove the `startNodeServer` task registration.
- Remove the `preBuild` task dependency on `startNodeServer`.

## Verification Plan

### Manual Verification
- Run `flutter build apk` (or `flutter run`) in the `mobile` directory and verify that it no longer hangs at the "Sage server running" message.
- Verify that the app still connects to the server when the server is started separately (e.g., via `run.ps1`).
