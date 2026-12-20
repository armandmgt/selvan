require "test_helper"

# `GET /` as JSON and `GET /notifications.json` (issues #32, #75): the native
# dashboard and its tab badge. Golden files are read by the iOS/Android decoders.
class DashboardJsonTest < ActionDispatch::IntegrationTest
  golden_clock

  # Explicit ids and dates so the golden file does not depend on fixture
  # timestamps or sequences.
  def create_data_user
    user = User.create!(id: 9_000_001, email_address: "data@example.com", name: "Data",
                        password: "password", email_verified_at: GoldenFileHelper::GOLDEN_NOW)
    bike = user.gears.create!(id: 9_000_002, kind: "bike", name: "Bike")
    bike.components.create!(id: 9_000_003, kind: "chain", service_interval_km: 100, installed_on: Date.new(2025, 1, 1))
    bike.components.create!(id: 9_000_004, kind: "tires", service_interval_km: 10_000, installed_on: Date.new(2025, 1, 1))
    ride = ->(id, name, sport, at, **attrs) {
      user.activities.create!(id: id, name: name, sport: sport, start_time: at, end_time: at + 1.hour,
                              location: "Paris", active_time: "PT3600S", **attrs)
    }
    ride.(9_000_010, "Today ride", "bike", Time.utc(2026, 1, 15, 7), distance: 40_000, total_elevation_gain: 400,
          max_speed: 12.5, gear: bike)
    ride.(9_000_011, "Last week run", "run", Time.utc(2026, 1, 7, 8), distance: 10_000, total_elevation_gain: 50,
          max_speed: 4.0)
    ride.(9_000_012, "Last year ride", "gravel_ride", Time.utc(2025, 6, 1, 8), distance: 90_000, total_elevation_gain: 900,
          max_speed: 15.0, gear: bike)
    ride.(9_000_013, "Unnamed", "bike", Time.utc(2026, 1, 14, 8), distance: 5_000, name_pending: true)
    user
  end

  def create_empty_user
    User.create!(id: 9_000_020, email_address: "empty@example.com", name: "Empty",
                 password: "password", email_verified_at: GoldenFileHelper::GOLDEN_NOW)
  end

  test "dashboard JSON for a user with data" do
    login(create_data_user)

    get root_path(format: :json)

    assert_response :success
    assert_golden "dashboard_show"
  end

  test "dashboard JSON for a user with no data" do
    login(create_empty_user)

    get root_path(format: :json)

    assert_response :success
    assert_golden "dashboard_show_empty"
  end

  # What the native apps send: the root route has no `.json` form.
  test "dashboard JSON is picked by the Accept header on the bare root" do
    login(create_data_user)

    get "/", headers: { "Accept" => "application/json" }

    assert_response :success
    assert_golden "dashboard_show"
  end

  test "dashboard JSON requires authentication" do
    get root_path(format: :json)

    assert_response :unauthorized
    assert_equal "unauthenticated", response.parsed_body.dig("error", "code")
    assert_nil response.location
  end

  test "dashboard JSON answers 304 on a repeat" do
    login(create_data_user)

    get root_path(format: :json)
    etag = response.headers["ETag"]
    assert etag.present?

    get root_path(format: :json), headers: { "If-None-Match" => etag }
    assert_response :not_modified
  end

  test "dashboard HTML is unchanged" do
    login(users(:one))
    get root_path
    assert_response :success
    assert_equal "text/html", response.media_type
  end

  test "notifications JSON counts names to give and overdue components" do
    login(create_data_user)

    get notifications_path(format: :json)

    assert_response :success
    assert_golden "notifications_show"
  end

  test "a warning component is not overdue" do
    user = create_empty_user
    bike = user.gears.create!(kind: "bike", name: "Bike")
    bike.components.create!(kind: "chain", service_interval_km: 100, installed_on: Date.new(2025, 1, 1))
    user.activities.create!(name: "Ride", sport: "bike", gear: bike, location: "Paris", active_time: "PT3600S", distance: 95_000,
                            start_time: Time.utc(2026, 1, 10), end_time: Time.utc(2026, 1, 10, 1))
    login(user)

    get notifications_path(format: :json)

    assert_equal({ "awaiting_name" => 0, "components_overdue" => 0 }, response.parsed_body)
  end

  test "notifications JSON requires authentication" do
    get notifications_path(format: :json)

    assert_response :unauthorized
  end

  test "notifications JSON answers 304 on a repeat" do
    login(users(:one))

    get notifications_path(format: :json)
    etag = response.headers["ETag"]
    assert etag.present?

    get notifications_path(format: :json), headers: { "If-None-Match" => etag }
    assert_response :not_modified
  end

  test "the web bell counts what the notifications endpoint counts" do
    user = create_data_user
    login(user)

    get root_path

    counts = user.notification_counts
    assert_equal({ awaiting_name: 1, components_overdue: 1 }, counts)
    assert_select "#navbar_name_prompts[data-bridge--notification-count-count-value=?]", counts.values.sum.to_s
  end
end
