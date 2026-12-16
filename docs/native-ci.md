# Native checks: tests, CI and the beta gate

Implements #49 (`mise run test`), #50 (CI jobs and required checks) and #53
(`prod-smoke` gate in `fastlane beta`), all under #48.

## `mise run test` (#49)

| Platform | Command | What it runs |
| --- | --- | --- |
| Android | `cd native/android && mise run test` | `./gradlew :app:testDebugUnitTest`: every JVM test, Robolectric and Roborazzi (verify mode) included |
| iOS | `cd native/ios && mise run test` | `scripts/test.sh`: `xcodegen generate`, then `xcodebuild test` on the pinned simulator |

Both exit non-zero on any failure.

**iOS test bundles (#51).** The Selvan scheme runs two bundles:

- `SelvanLogicTests` (`native/ios/Tests/Logic/`) is hostless. It compiles the logic
  sources it covers straight into the bundle (listed in `project.yml`), so it
  never launches the app: no Hotwire shell, no `localhost:3000`. A new logic test
  that reaches a new source file adds that file to the target's `includes`.
- `SelvanSnapshotTests` (`native/ios/Tests/Snapshots/`) stays hosted by the app,
  so image snapshots render in the environment they were recorded in. `mise run test:record` re-records snapshots
(Roborazzi PNGs on Android, `__Snapshots__/` on iOS); review and commit the diff.

**iOS pins.** Xcode is in `native/ios/.xcode-version`; the simulator (device and
iOS runtime) is `SELVAN_SIM_DEVICE` / `SELVAN_SIM_OS` in `native/ios/mise.toml`.
`scripts/pinned-simulator.sh` picks that simulator, boots it, and fails with the
list of available ones when it is missing. Change the pins and re-record together.

**iOS snapshots** (swift-snapshot-testing): `.dump` text snapshots are strict
everywhere. Image snapshots go through `ImageSnapshots.assert`
(`native/ios/Tests/Snapshots/SnapshotSupport.swift`): strict only when Xcode and the
simulator match the pins, otherwise skipped with a warning on stderr. Setting
`SELVAN_SIM_UDID` runs on another simulator (and so skips image snapshots).

**Android snapshots** (Roborazzi on Robolectric): verify is the default;
`-Proborazzi.record` records. A changed snapshot fails the build.

## CI jobs (#50)

`.github/workflows/ci.yml` adds `changes` (path filter), `native-android`
(ubuntu), `native-ios` (macos) and one always-running gate per platform,
`native-android-gate` and `native-ios-gate`. Native jobs run when a PR touches
`native/<platform>/**`, `test/fixtures/api/**` (golden files),
`app/views/**/*.json.jbuilder`, or the workflow itself. A gate is green when its
native job passed or was skipped, red when it failed or path detection failed.

### Branch protection checklist (maintainer, GitHub settings)

Not done by the agent: this is a repository setting. Settings > Branches > rule
for `main` (or Settings > Rules > Rulesets):

- [ ] Require status checks to pass before merging.
- [ ] Add required checks: `test`, `lint`, `native-android-gate`.
- [ ] Do **not** add `native-android`, `native-ios` or `native-ios-gate`
      (skipped jobs would block merges; the iOS gate stays informational until #51).
- [ ] Merge the workflow change first and let it run once on a PR, so the check
      names appear in the picker.
- [ ] Once `native-ios` has ten consecutive green runs after #51, add
      `native-ios-gate` to the required checks.

CLI equivalent (review before running):

```sh
gh api -X PUT repos/armandmgt/selvan/branches/main/protection \
  -f 'required_status_checks[strict]=false' \
  -f 'required_status_checks[contexts][]=test' \
  -f 'required_status_checks[contexts][]=lint' \
  -f 'required_status_checks[contexts][]=native-android-gate' \
  -F enforce_admins=false -F required_pull_request_reviews=null -F restrictions=null
```

(That call replaces existing protection settings; prefer the UI if `main` already
has rules.)

## `fastlane beta` prod-smoke gate (#53)

`beta` on each platform runs, in order, aborting on any red:

1. fail fast unless `SMOKE_EMAIL` and `SMOKE_PASSWORD` are set;
2. `mise run test`;
3. a Release build pointed at production (iOS: simulator build; Android: signed
   release APK on an emulator, `SELVAN_AVD` names the AVD to boot unprompted);
4. `maestro test --include-tags prod-smoke -e SMOKE_EMAIL=… -e SMOKE_PASSWORD=…
   maestro` with `native/{ios,android}/maestro/prod_smoke.yaml`: sign in, the
   Activités tab loads, upload a recording, delete that activity (a sweep at the
   start also deletes one stranded by an earlier red run);
5. archive and upload.

`release` is unchanged. **Ordering rule:** `kamal deploy` the JSON a build uses
first, then cut the native build, because the smoke runs against production.

The smoke account itself is #52 (human task).
