# Selvan Android (Hotwire Native)

Native Android shell around the Selvan web app, built with
[Hotwire Native](https://native.hotwired.dev/). It wraps the existing Rails
site in a `WebView`, shares its cookie session for auth, and presents screens
according to the path configuration served at `/configurations/android_v3`.

## Prerequisites

- JDK 17+
- Android SDK (compileSdk 35, minSdk 28) — e.g. via Android Studio
- An Android emulator or device

## Configure the SDK location

Create `native/android/local.properties` (gitignored) pointing at your SDK:

```properties
sdk.dir=/Users/<you>/Library/Android/sdk
```

## Build & run

1. Start the backend from the repo root:
   ```bash
   docker compose up -d db
   bin/dev-native
   ```
   `bin/dev-native` is `bin/dev` with Herb debug mode and Hotwire Spark
   turned off (`SELVAN_NATIVE_DEV=1`): both inject dev-only markup that makes
   the native web views misbehave (see CLAUDE.md, "Native apps"). Use it for
   `mise run debug` and Maestro runs (Maestro 2.12.1, see CLAUDE.md).
2. Build and install on a running emulator:
   ```bash
   cd native/android
   ./gradlew :app:installDebug
   adb shell am start -n fr.armandmgt.selvan/.main.MainActivity
   ```
   Or open `native/android` in Android Studio and press **Run**.

DEBUG builds point at `http://10.0.2.2:3000` — the alias the Android emulator
uses to reach the host's `localhost` (see `app/build.gradle.kts`,
`BuildConfig.BASE_URL`). Cleartext HTTP to that host is whitelisted in
`res/xml/network_security_config.xml`; production
(`https://selvan.app`) stays HTTPS-only. Release builds target
production.

Log in with your normal Selvan credentials — the web login form renders inside
the native shell (the web navbar is hidden for native clients by `native.css`).

## Layout

| Path | Purpose |
| --- | --- |
| `app/build.gradle.kts` | App module, deps, dev/prod `BASE_URL` |
| `…/SelvanApplication.kt` | Hotwire config + path-configuration loading |
| `…/main/MainActivity.kt` | `HotwireActivity` with one navigator host per tab |
| `…/main/AppTabBar.kt`, `TabBarState.kt` | App-owned Compose tab bar and the plain state behind it, the FAB and its badge |
| `…/features/web/WebFragment.kt` | Default web destination (`hotwire://fragment/web`) |
| `…/features/planner/` | Native route planner: `PlannerModel` (waypoints, history, hit test, save, save as new, GPX import, edit), `PlannerApi`, `PlannerScreen` (handles, ⋯ menu), `PlannerSheet` (peek/expanded bottom sheet), `PlannerMap` (MapLibre + projection), `PlannerActivity`; reached only in Debug builds through `DebugPlannerRouteDecisionHandler` (`adb shell run-as fr.armandmgt.selvan touch files/native_planner`, then restart) |
| `res/layout/activity_main.xml` | Tab `NavigatorHost`s, the tab bar `ComposeView` and the FAB |
| `res/xml/network_security_config.xml` | Dev cleartext whitelist |
| `app/src/main/assets/json/path-configuration.json` | Bundled fallback path config |

## Native API client and token

`auth/AuthSession` owns the one OkHttp client every native screen uses. After
sign-in, `AuthenticationComponent` (the `bridge--authentication` connect event)
swaps the webview cookie for a bearer token via `GET /session.json`; the token
is AES-GCM encrypted with a Keystore key in `filesDir/native_token.bin`. The
client adds `Authorization: Bearer` and `User-Agent: Selvan-Android/<versionCode>`,
re-exchanges once on a 401, and signs out locally on a second one. Activities
observe `AuthSession.state` and swap their root (`LoginActivity`, `MainActivity`,
`UpdateRequiredActivity` on a 426). Sign-out goes through `signOutLocally()`.
JVM tests (`MockWebServer`) are in `src/test/.../auth/`.

## Native Activités list

`features/activities/` is the native Activités tab root (Compose): `ActivitiesApi`
decodes `GET /activities.json` (keyset `page` cursor) through the `AuthSession`
client, `ActivitiesListModel` owns paging and every refetch trigger (screen
appears, pull-to-refresh, re-tapping the tab), `ActivityRow` is the reusable
row, and a row tap hands `/activities/:id` to the tab's Hotwire navigator
(ADR 0007). `MainActivity` tells it about tab switches through `TabEvents`.

`android_v2` maps `/activities` to it; builds on `android_v1` keep the web page.

## Native Tableau de bord

`features/dashboard/` is the native tab root (`GET /.json`, `/notifications.json`,
`PATCH /activities/:id.json` for the inline naming). `DashboardModel` holds the
refetch rules (screen becomes visible, pull-to-refresh, re-tapping the tab) and
the naming flow; `NotificationBadge` feeds the count on the Tableau de bord tab
(refetched on app foreground and after every dashboard fetch; Hotwire pages set
it over the `notification-count` bridge). Rows hand a path (`/activities/12`,
`/gears/3`, `/records`) to the Hotwire navigator.

The served path configuration does not map `/` to it yet. To try it in a Debug
build, switch it on with a marker file and restart the app (it then loads the
bundled `src/debug/assets/json/path-configuration-native-dashboard.json`
instead of the server's config):

```bash
adb shell run-as fr.armandmgt.selvan touch files/native_dashboard   # on
adb shell run-as fr.armandmgt.selvan rm files/native_dashboard      # off
```

## Native activity detail

`android_v3` marks `/activities/:id` with `native_screen: activity_detail`.
The detail is an Activity of its own (`ActivityDetailActivity`), not a fragment
destination, so `ActivityDetailRouteDecisionHandler` starts it before cross-tab
routing runs; Back returns to whatever screen linked to it.

### Actions

`features/activity/ActivityDetailController` is the detail's screen model: it owns the loaded
state and every action. `ActivityActionsApi` makes the writes (`PATCH` visibility,
`DELETE`, `PATCH /best_efforts/:id` with `removed`); a failed call leaves the state alone and
shows the envelope's `message`. Retirer / Rétablir and Supprimer are native confirms. Share
opens the Android Sharesheet (only with a `share_url`); Modifier pushes the Hotwire
`/activities/:id/edit` modal and the next `onResume` refetches; "Classement" and
"Créer un segment" push Hotwire pages. Tapping an effort highlights its `start_s`..`end_s` on the map.

## Tests

```bash
mise run test   # ./gradlew :app:testDebugUnitTest
```

The tab bar snapshot (`src/test/snapshots/`) is verified with Roborazzi;
re-record it with `./gradlew :app:testDebugUnitTest -Proborazzi.record`. If
Kotlin fails with an `InvalidPathException` on accented test names, run Gradle
under a UTF-8 locale (`LC_ALL=C.UTF-8`).

## Release to Google Play (closed testing → production)

Releases are managed with [fastlane](https://docs.fastlane.tools/) — version
codes, AAB uploads, and track promotions stay on the command line instead of
in the Play Console web UI. Builds go to the **closed testing** (`alpha`)
track: distribution to a defined tester list/group, and — for new personal
developer accounts — the track that satisfies Google's 12-testers-for-14-days
requirement before production access.

### One-time setup

1. **Release keystore.** Generate one and stash it outside the repo (or in
   `native/android/` — `.jks` files are gitignored):
   ```bash
   cd native/android
   keytool -genkey -v -keystore selvan-release.jks -alias selvan \
     -keyalg RSA -keysize 2048 -validity 10000
   cp keystore.properties.example keystore.properties
   # then edit keystore.properties with the real passwords
   ```
   **Back up the keystore** — losing it means you can never update the app
   under the same package name.

2. **Create the app in Play Console.** Go to
   [play.google.com/console](https://play.google.com/console), create a new
   app `Selvan`, then fill out the mandatory store listing (short/long
   description, feature graphic, screenshots, content rating, target
   audience, data safety, privacy policy URL). Google requires the **first**
   AAB to be uploaded via the web UI — `fastlane supply` cannot create a new
   app. Build one with `./gradlew :app:bundleRelease` (output:
   `app/build/outputs/bundle/release/app-release.aab`) and upload it to the
   **closed testing** (Alpha) track from the Play Console. All subsequent
   uploads go through fastlane.

3. **Service account for the Play Developer API.**
   - In Play Console → Setup → API access, link a Google Cloud project (or
     create one), then create a new service account.
   - In Google Cloud → IAM, create a JSON key for the service account and
     download it (only available once).
   - Back in Play Console → Users and permissions, invite the service
     account's email and grant it **Admin (all permissions)** for the Selvan
     app (or at minimum: Release manager + view app information).

4. **Drop the JSON key** at
   `~/.config/play-publisher/gplay-amgt-ae423ca5782f.json` (or set
   `PLAY_STORE_JSON_KEY=/path/to/key.json`).

5. **Install gems:**
   ```bash
   cd native/android
   bundle install
   ```

### Day-to-day

```bash
cd native/android
mise run testflight   # → bundle exec fastlane beta
```

This fetches the highest `versionCode` from the Play closed-testing (`alpha`)
track, bumps to `latest + 1`, builds a signed AAB with that code (via
`-Pselvan.versionCode=N` — no file mutation), and uploads to the closed-testing
track. `versionName` lives in `app/build.gradle.kts`; bump it there when you
cut a new marketing version.

When the current closed-testing build looks good, promote it to production:

```bash
mise run release      # → bundle exec fastlane release
```

This does not re-upload — it just moves the existing artifact from `alpha`
to `production`.

## Not yet implemented

Native bridge components (toolbar buttons, notification badge, push) are
planned follow-ups. The web side already ships the
matching Stimulus bridge controllers under
`app/javascript/controllers/bridge/`.
