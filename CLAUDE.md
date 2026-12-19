# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Setup

After a fresh clone (or worktree creation), compile the vendored `ruby_fit` native
extension before running anything — the app won't boot without it:

```bash
cd lib/ruby_fit && rake compile
```

Running the native iOS/Android apps additionally requires Xcode / the Android
SDK, plus the per-platform `mise` tasks under `native/<platform>/` — see
[`docs/native.md`](docs/native.md).

## Commands

```bash
docker compose up -d db        # Start PostgreSQL + PostGIS (dev/test DB lives here, NOT brew postgres)
bin/dev                        # Start dev server (web + Tailwind watch via Foreman)
bin/dev-native                 # Same, without Herb debug mode / Hotwire Spark — use for native work
bin/rails test                 # Run all tests
bin/rails test test/path/file  # Run a single test file
bin/rails test:system          # Run system tests (Capybara/Selenium)
bin/rubocop -f github          # Lint Ruby code
bin/brakeman --no-pager        # Security scan
bin/rails db:prepare           # Create and migrate database
bin/rails db:migrate:with_data # Run schema + data migrations (data_migrate gem)
```

Locally, the database runs in Docker (`docker-compose.yml`: `postgis/postgis:17-3.7`, role
`selvan`, db `selvan_development`, port 5432). Always use `docker compose up -d db` — do not start a
locally installed (e.g. Homebrew) Postgres, which won't have this data. Cloud sessions have no
Docker: `.claude/hooks/session-start.sh` starts the container's Postgres 17 + PostGIS on the
same role and port and prepares the test database.

**Dev login:** the dev DB has a ready user (`test@example.com` / password `dev`), and the
login form pre-fills both fields, so to sign in (web or the native shells against the dev
server) just open the login page and submit — no typing needed. Don't change this user's
password; the pre-fill expects `dev`.

## Workflow

- Commit directly to the current branch (usually `main`); do not create new branches unless explicitly asked.
- Publish via a PR: GitHub rejects direct pushes to `main` (it requires the `native-ios-gate`
  check), so push the commits to a `claude/<slug>` branch and open a PR from it.

### Pull Requests

- Open PRs with `gh pr create --base main`.
- **Write the PR body with the `mattpocock-skills:pr` skill** (invoke it before opening the PR): Summary, Evidence (before/after), Merge Danger. If the skill isn't available, use those three headings anyway. End the body with `Closes #<issue>` when the PR resolves an issue.
- **Capturing UI screenshots:** reuse the Capybara/Selenium system-test harness — write a throwaway test under `test/system/` that logs in (`login(users(:one))`, password `password`), opens the UI, and calls `page.save_screenshot(Rails.root.join("tmp/<name>.png").to_s)`, then delete the test after the run. **Always capture both a desktop and a mobile view** (not just one). For the mobile view, resize first: `page.driver.browser.manage.window.resize_to(390, 844)`, then re-`visit` and save a separate `<name>-mobile.png`. Embed both in the PR body.
  - Before running, build CSS with `bin/rails tailwindcss:build` (`bin/rails server` alone does **not** compile Tailwind, so screenshots come out unstyled).
  - The test DB load shells out to `psql`: mise installs a prebuilt one (`mise install`, conda-forge); pass `PGHOST=localhost PGUSER=selvan PGPASSWORD=password`. If the test DB is stale, drop/recreate `selvan_test` and load `db/structure.sql` with that `psql`.
- **Attaching screenshots:** never commit them. Reference each file from the body (`![Desktop](./tmp/<name>.png)`) and pass it with `--attach` to `gh pr create`, `gh pr edit` or `gh pr comment`: gh uploads it and rewrites the reference to the hosted copy. Native screenshots (Maestro `takeScreenshot`) go the same way. Open the PR afterwards and check the images render.
- **Maintainer-only setup** (local tool paths) lives in an untracked `CLAUDE.local.md`. Read it when present; never commit its contents.

## Deployment

Deploy is manual via Kamal: commit your changes, then run `kamal deploy`.

## Native apps (Hotwire Native)

iOS and Android shells under `native/` wrap the web app. Before native work (running
the shells, Maestro flows, path configuration, bridge components, native-only styling),
read [`docs/native.md`](docs/native.md).

## Architecture

**Selvan** is a Rails 8.1 cycling/running activity tracker — a self-hosted Strava alternative. French is the default locale (`i18n.default_locale = :fr`).

**Stack:** Rails 8.1, PostgreSQL + PostGIS, Hotwire (Turbo + Stimulus), Tailwind CSS, Importmap (no Node build step), Solid Cache/Queue/Cable/Errors, Active Storage, Kamal for deployment.

**Frontend:** ERB views with Stimulus controllers for interactivity. MapLibre GL for GPS maps, Chart.js for activity metrics. No separate JS build — everything goes through Importmap (`config/importmap.rb`).

### Core Models

- **User** — `has_secure_password`, `has_many :sessions, :activities`, `has_one :igpsport_connection`
- **Activity** — belongs to User, `has_one_attached :fit_file`, `has_many :activity_data_points`. Includes `ActivityCharts` concern (provides `chart_data` for speed/cadence/power/heart_rate). The `sport` enum spans 14 types (`bike`, `mountain_bike_ride`, `gravel_ride`, `run`, `trail_run`, `hike`, `swim`, …); `SPORT_CATEGORY` groups them into `:cycling` / `:running` / `:other` (`Activity#sport_category`).
- **ActivityDataPoint** — per-second metrics (speed, cadence, power, heart_rate) with PostGIS Point geometry for location
- **Session** — custom session model (not Rails default); stores `user_agent` and `ip_address`
- **IgpsportConnection** — belongs to User; stores `encrypts`-ed iGPSport `email` / `password` / `access_token` for automatic sync
- **Current** — thread-local `Current.session` / `Current.user` via `Authentication` concern on ApplicationController

The root page (`/`) is the stats dashboard — `activity_feeds#index`.

### Activity Import Pipeline

Activities come from three sources, all converging on the extractors in `app/lib/`:

1. **Direct upload** — `ActivitiesController#create` dispatches by extension: `.gpx` → `Activity#parse_gpx_file` (`GpxExtractor`, Nokogiri-based), otherwise `Activity#parse_fit_file` (`FitExtractor`, vendored `RubyFit::Parser` in `lib/ruby_fit/`).
2. **Strava export** — `StravaImportService` walks the ZIP, handling `.fit` / `.fit.gz` / `.gpx` / `.gpx.gz` (gzip-decompressed first), with deduplication.
3. **iGPSport sync** — `IgpsportSyncJob` (recurring hourly, see below) runs `IgpsportSyncService`, which uses `IgpsportClient` to authenticate and download rides.

All extractors: extract metrics → create `ActivityDataPoint` records → reverse geocode the first valid GPS point via `NominatimClient` (resolved to town/commune level, off for the Strava and iGPSport imports, whose activities get their town afterwards from `LocateActivityJob`) → build a PostGIS LineString path from all valid GPS points.

### Key Patterns

- **Authentication:** Signed cookies (`httponly`, `same_site: :lax`), `Current` model for thread-local context. No Devise.
- **Geospatial:** RGeo with simple Mercator factory. Activity paths stored as PostGIS LineString; data points as PostGIS Point.
- **Multiple databases:** `primary`, `solid_cache`, `solid_queue`, `solid_cable`, `solid_errors` — configured in `config/database.yml`.
- **Admin namespace:** `Admin::UsersController` under `/admin` with `admin: true` route constraint.
- **Schema format:** SQL (`db/structure.sql`), not Ruby — required by PostGIS.
- **Strava import:** `StravaImportsController` + `StravaImportService` handle ZIP extraction, `.fit` / `.fit.gz` / `.gpx` / `.gpx.gz` processing, and deduplication.
- **iGPSport sync:** `IgpsportConnection` (per-user, encrypted credentials) managed via `igpsport_connection` controller. `IgpsportSyncService` + `IgpsportClient` pull rides; `IgpsportSyncJob` runs hourly (`config/recurring.yml`, Solid Queue).

## Agent skills

### Issue tracker

Issues and specs live as **GitHub issues** (`gh` CLI), inferred from the `origin` remote. See `docs/agents/issue-tracker.md`.

### Triage labels

Default five-role vocabulary (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `CONTEXT.md` + `docs/adr/` at the repo root. See `docs/agents/domain.md`.