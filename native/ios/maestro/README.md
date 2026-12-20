# iOS Maestro flows

Non-regression checks for the Hotwire Native iOS shell. Flows run against a
booted simulator with the **debug** build of `app.selvan` already
installed (the `mise run debug` task takes care of that).

## Run one flow

```sh
cd native/ios
maestro test maestro/auth_modal.yaml
```

## Run them all

```sh
maestro test maestro
```

## Prereqs

- Maestro **2.12.1** (`~/.maestro/bin/maestro --version`; the CLI is not on
  `PATH`, call it by that path or alias it). The Android flows in
  `native/android/maestro/` use the same version.
- A simulator booted: `cd native/ios && mise run simulator`.
- The Selvan Debug app installed on it: `mise run debug` once.
- Rails dev server running with the native profile (`bin/dev-native`, from
  the repo root — not plain `bin/dev`, whose Herb debug markup and Hotwire
  Spark make flows fail spuriously) so `localhost:3000` is reachable; the
  default dev user is `test@example.com` / `dev` (seeded by `db/seeds.rb`).

## Flows

- `auth_flow.yaml` — Cold-launches the app with state cleared, asserts the
  unauthenticated root navigator is showing the login page **and no tab bar**,
  signs in, and verifies the tab-bar root takes over with both tabs working.
- `auth_logout.yaml` — Signs in, opens the top-bar overflow, taps Se
  déconnecter, and verifies the tab bar is gone and we're back on the login
  page. Exercises the `is_after_sign_out_path` path-property hand-off that
  swaps the window root back to the unauthenticated navigator.
- `activities_list.yaml` — Opens the native Activités list (path configuration
  `ios_v3`), opens a row's native detail, pops back by reselecting the tab, and
  pulls to refresh.
- `activity_detail_native.yaml`, `activity_detail_efforts.yaml`,
  `activity_detail_visibility.yaml` — The native detail's sections, Retirer then
  Rétablir on a best effort, and Privée then Partageable from the "⋯" menu. They
  open the newest activity, which must be shareable and have GPS, altitude and
  a best effort (e.g. `test/fixtures/files/fit/run.fit`); each leaves it as found.
- `activity_detail_cross_tab.yaml` — A recent activity on the native dashboard
  (path configuration `ios_v5`) opens the native detail in the Activités tab.
- `name_prompt_flow.yaml` — Names an activity from the native dashboard: its row
  leaves, the recent row takes the name and the tab badge drops by one. Needs two
  activities awaiting a name (the flow's header has the command).
- `activity_detail_delete.yaml` — Records a short ride, deletes it from its
  native detail and lands on the Activités list without it.
- `activities_list_revoked.yaml` — Run right after `activities_list.yaml` and
  `bin/rails runner 'Session.destroy_all'`: a pull to refresh on the native
  list gets a 401 and lands the app on sign-in.
