# Native JSON API conventions

How the JSON that the native screens read is shaped. The decision to serve it
from the HTML controllers is [ADR 0008](adr/0008-native-json-is-served-by-the-html-controllers.md);
this page is the house style every `format.json` branch follows.

## Values

- **SI units only:** metres, seconds, metres per second, watts, bpm. No km, km/h
  or pace. All display formatting happens in the app.
- **Timestamps** are UTC ISO 8601, to the second (`2026-01-15T09:30:00Z`):
  `.utc.iso8601` in the view. The apps show them in the device's time zone.
  Clients still parse any offset (`+01:00`), never a local wall-clock time.
  Durations are a number of seconds, not an ISO 8601 duration.
- **Enums** are their Rails keys (`"mountain_bike_ride"`, `"private"`), never a
  translated label.
- **No French strings**, except the error `message` below. User-entered text
  (activity names, descriptions) is data, not a label, and comes back as typed.
- Large numeric series are plain arrays, not one object per point.

## Bodies are Jbuilder views

A success body is a Jbuilder view beside the HTML one
(`app/views/activities/update.json.jbuilder`), so the action only picks the
format. A shape that more than one endpoint returns is a partial
(`best_efforts/_best_effort.json.jbuilder`). A body lists its fields
explicitly: what the client sent never decides the shape. Errors don't go
through views; they use `render_json_error` below. `sessions#show` still
renders its hash inline and predates this rule.

## Changes are additive only

There's no version in the URL or in a header. Add fields and endpoints freely;
never rename, retype or remove one that a shipped build reads. To change one,
ship its replacement beside it, then remove the old one only once
`NativeClient::MINIMUM_NATIVE_BUILD` is past every build that reads it.

## Native builds

The apps send `Selvan-iOS/<build>` or `Selvan-Android/<build>` as their User-Agent
(`NativeClient.from_user_agent`). On JSON, a build below its platform's
`MINIMUM_NATIVE_BUILD` gets a **426** `upgrade_required` before authentication,
and the app shows an "update the app" screen. `allow_browser` doesn't guard
these User-Agents, so they get through.

## Errors

One envelope, rendered with `render_json_error(code, status:, fields: nil)`:

```json
{ "error": { "code": "validation_failed", "message": "Certaines informations ne sont pas valides.", "fields": { "name": ["blank"] } } }
```

- `code` is what the app branches on.
- `message` is French, written on the server and ready to show. It comes from
  `api.errors.<code>` in `config/locales/fr.yml`.
- `fields` is only present on `validation_failed`
  (`render_json_validation_failed(record)`): each attribute maps to its error
  keys (`blank`, `too_long`, …).

| Status | `code` |
|---|---|
| 401 | `unauthenticated` |
| 404 | `not_found`, also for another user's record. `ActiveRecord::RecordNotFound` renders it on JSON. |
| 422 | `validation_failed`, or a domain code (`no_route`, `too_many_waypoints`, …) |
| 426 | `upgrade_required` |
| 502 | `routing_failed` |

The route planner (`preview`, `create`, `update`, `import_gpx`) uses the
envelope, with the domain codes `invalid_input`, `too_many_waypoints`,
`no_route` and `gpx_*`. `activities#create`'s `{ "errors": [...] }` predates it
and keeps its shape until `MINIMUM_NATIVE_BUILD` is past the builds that read it.

## No redirects

Every action the apps call has an explicit `format.json` branch: `DELETE` → 204,
`PATCH` → 200 with every field it can change, whichever were sent (a
side effect, like a sport change dropping the gear, shows up too). An `after_action` in `ApplicationController`
raises `JsonRedirectError` when a JSON response is a 3xx, in development and
test, so a forgotten branch fails CI. Production only logs it.

## Tests and golden files

Each endpoint has an `ActionDispatch::IntegrationTest` covering 401, another
user's record (404), the happy path and its errors. The happy path is compared
to a committed golden file:

```ruby
class ActivitiesJsonTest < ActionDispatch::IntegrationTest
  golden_clock # pins `now` to GoldenFileHelper::GOLDEN_NOW

  test "show" do
    get activity_path(activities(:one), format: :json), headers: …
    assert_golden "activity_show" # test/fixtures/api/activity_show.json
  end
end
```

`UPDATE_GOLDEN=1 bin/rails test …` rewrites the files; review the diff before
committing. The iOS and Android decoder tests read the same files, so golden
output must be deterministic: use fixtures (stable ids), `golden_clock`, and no
random or wall-clock values.

## Endpoints

### `GET /activities/:id.json`

The light detail document: the summary fields (`id`, `name`, `sport`,
`start_time`, `distance`, `moving_time`, …), `description`, `visibility`,
`share_url` (null unless shareable), `gear`, `effort_score` (`value`, `band`,
`source`), `heart_rate_zones` and `power_zones` (null without data or without a
max HR / FTP), `best_efforts` (with `removed`), `segment_efforts`, and `track`,
a GeoJSON LineString simplified to about 10 m (null without GPS). Efforts carry
their range as `start_s` / `end_s`, elapsed seconds since the activity's start,
which line up with `elapsed_s` in the streams. Only the owner reads it, so the
track is never trimmed by map privacy. Sends an ETag covering the activity, its
user, gear and efforts.

### `GET /activities/:id/streams.json`

Aligned, downsampled series: `elapsed_s`, `distance` (m), `coordinate`
(`[lng, lat]` or null), `altitude`, `speed`, `cadence`, `power`, `heart_rate`.
One uniform stride caps them at 1,000 points; index `i` of every array is the
same moment. Values the activity lacks are null.

### Dashboard: `GET /`, `GET /notifications.json`

The root route takes no `.json` extension (`/.json` is a 404): ask for `/` with
`Accept: application/json`.

`ActivityFeedsController#index` answers `periods[]` (`week` / `month` / `year` /
`all`: `distance`, `moving_time`, `elevation_gain`, `count`, `delta_pct`,
`active_count`, `buckets: [{ start, distance }]` in today's Europe/Paris,
Monday-start bucketing), `awaiting_name[]`, `overdue_components[]`, `records`
(`cycling` / `running`, `null` when empty) and `recent[]` (the
`activities/_activity_summary` partial). The app computes bar heights and every
label. `GET /notifications.json` answers `{ awaiting_name, components_overdue }`,
from `User#notification_counts`, which the web bell uses too. Overdue means past
the service interval, never `warning`. Both send ETags and answer 304 on a repeat.
