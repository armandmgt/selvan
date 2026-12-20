# Native apps (Hotwire Native)

The Rails app is wrapped by native iOS and Android apps under `native/`, using
Hotwire Native (Strada bridge). The web side and the native shells share
identifier `app.selvan`.

- **Layout:** `native/ios/` is an Xcode project — generated from `project.yml`
  via `xcodegen`. `native/android/` is a Gradle project.
- **Dev server for native work: `bin/dev-native`, not `bin/dev`.** It sets
  `SELVAN_NATIVE_DEV=1`, which `config/environments/development.rb` reads to turn
  off two dev-only features that make the native web views fail where
  production doesn't: Herb/ReActionView `debug_mode` (wraps ERB output in
  `<span>`s even inside `<head>`, so the parser closes `<head>` early, tracked
  assets differ between pages, `pageInvalidated` fires on every push and iOS
  screens stick) and Hotwire Spark (live-swaps changed CSS, hiding the deploy
  trigger). Use it whenever the iOS/Android shells or Maestro flows hit the dev
  server; a failure seen only under plain `bin/dev` is not a real failure.
- **Run them:** each folder has a `mise.toml` exposing platform tasks (start
  `bin/dev-native` from the repo root first).
  - `cd native/ios && mise run debug` — boots an iOS simulator (auto-picks an
    available iPhone), regenerates `Selvan.xcodeproj` via `xcodegen` if missing,
    builds the Debug scheme, installs to the simulator, and launches the app.
    The `simulator` task can be run alone to just boot a device.
  - `cd native/android && mise run debug` — boots an emulator (first available
    AVD) if none is attached, then `./gradlew :app:installDebug` and starts
    `app.selvan/.main.MainActivity`. The `emulator` task boots alone.
- **Native tests — the agent's check: `mise run test`.** Run it in
  `native/ios` or `native/android` after changing that platform; it runs every
  unit test and exits non-zero on any failure (CI runs the same command). iOS
  pins Xcode (`.xcode-version`) and the simulator (`mise.toml`); image snapshots
  are strict only on that pin and skipped with a warning elsewhere. Android
  verifies Roborazzi snapshots. `mise run test:record` re-records snapshots.
  CI jobs, required checks and the `fastlane beta` gate: `docs/native-ci.md`.
- **Release ordering:** `fastlane beta` smoke-tests a Release build against
  production, so `kamal deploy` the JSON a build uses first, cut the native
  build second. `beta` needs `SMOKE_EMAIL` / `SMOKE_PASSWORD` in the
  environment. `prod-smoke` Maestro flows are not tagged `regression`; run the
  regression suite with `--include-tags regression`.
- **Verifying native changes — use Maestro, not `simctl` screenshots.** To debug
  or verify a native change, drive the running app with Maestro and read state
  from the accessibility tree; don't eyeball `xcrun simctl io … screenshot` PNGs.
  The Maestro binary is at `~/.maestro/bin/maestro` (not on `PATH`).
  The repo targets **Maestro 2.12.1**; check with `~/.maestro/bin/maestro --version`
  and upgrade with `curl -Ls "https://get.maestro.mobile.dev" | bash` (or
  `MAESTRO_VERSION=2.12.1` with that installer to pin).
  - `maestro hierarchy` dumps the on-screen tree as JSON. It **exposes WebView
    content** (activity names, section headers, tab labels appear as
    `accessibilityText`/`text`), so use it to discover and confirm locators
    instead of reading pixels.
  - Flows live in `native/{ios,android}/maestro/*.yaml` (tag `regression`), and
    run against `bin/dev-native`. Run
    one with `maestro test native/ios/maestro/<flow>.yaml`, or the whole suite
    with `maestro test native/ios/maestro/`. Keep the iOS and Android flows as
    mirrors. **Commit a flow when it guards a feature; discard throwaway
    debugging flows.**
  - Gotchas: after a login or tab-switch transition, insert
    `waitForAnimationToEnd` before asserting WebView text — the first query
    otherwise races the transition and the element reads as not-visible. A
    CSS-uppercased string (e.g. `text-transform` headings) surfaces uppercased on
    iOS but DOM-cased on Android, so match it with a tolerant alternation like
    `"ACTIVITÉS RÉCENTES|Activités récentes"`. `record_flow` drops a
    `record-review.png` in the CWD (a `takeScreenshot` artifact) — don't commit it.
- **Path configuration:** native apps fetch routing rules pre-login from
  `ConfigurationsController` (`/configurations/ios_v4`, `/configurations/android_v4`,
  both `allow_unauthenticated_access`). Versions are frozen once shipped: the
  current apps fetch v4, which adds the native-screen rules (`/activities` →
  the native Activités list, `/activities/:id` → the native activity detail,
  `/planned_routes/new` and `/planned_routes/:id/edit` → the native planner) on
  top of v1; v1 to v3 are still served to older builds. `MODAL_PATTERNS` (routes ending in
  `/new` or `/edit`) present modally; `AUTH_PATTERNS` (`/session/new`,
  `/users/new`) disable pull-to-refresh; everything else pushes onto the
  native nav stack. `UNAUTHENTICATED_PATTERNS` mark every page a signed-out
  user can reach (`unauthenticated: true`); in the login screen, a proposal to
  any other page means sign-in succeeded, so the shells cancel it, show a
  spinner and exchange the cookie for a token instead of rendering it. Android rules additionally route every URL to
  `hotwire://fragment/web`.
- **Native screens in progress:** a native screen stays out of the served path
  configuration until every section has landed on both platforms, then ships
  in the next path-configuration version (ADR 0007). `ios_v4` / `android_v4`
  route `/planned_routes/new` and `/planned_routes/:id/edit` to the native
  planner as a full-screen modal, so the Parcours FAB and the Hotwire
  Itinéraires list and detail open it. While a screen is still held back,
  Debug builds can switch it on with a launch argument. iOS Tableau de bord (`/`):
  `xcrun simctl launch booted app.selvan -nativeDashboard YES`
  (Maestro: `launchApp` with `arguments: { "-nativeDashboard": true }`, since
  Maestro passes keys as given).
- **Bridge components:** Stimulus controllers under
  `app/javascript/controllers/bridge/` (`navbar_buttons`, `notification_count`,
  `push_subscription`) implement the web side via `@hotwired/hotwire-native-bridge`
  (pinned in `config/importmap.rb`). Elements opt in with
  `data-controller="bridge--<name>"` and `data-bridge-*` attributes — e.g.
  `data-bridge-ios-image` / `data-bridge-android-image` carry SF Symbol /
  Material icon names that the native shell renders into its nav bar.
- **Native-only styling:** `app/assets/stylesheets/native.css` ships overrides
  scoped to the native webviews (hide the web navbar, etc.).
