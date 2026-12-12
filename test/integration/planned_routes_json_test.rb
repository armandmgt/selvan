require "test_helper"

# The route planner's JSON (issue #79, docs/native-json-api.md): bearer auth,
# the error envelope, and waypoints as a real array.
class PlannedRoutesJsonTest < ActionDispatch::IntegrationTest
  golden_clock

  WAYPOINTS = [ [ 2.35, 48.85 ], [ 2.36, 48.86 ] ].freeze

  teardown { restore_brouter_client_new }

  setup do
    @user = users(:one)
    @headers = bearer_for(@user)
    @json = @headers.merge("Content-Type" => "application/json")
  end

  # preview

  test "preview" do
    stub_brouter_success

    post preview_planned_routes_path(format: :json),
         params: { sport: "bike", waypoints: WAYPOINTS }.to_json, headers: @json

    assert_response :success
    assert_nil response.parsed_body["geojson"]
    assert_golden "planned_route_preview"
  end

  test "preview without a bearer is 401" do
    post preview_planned_routes_path(format: :json),
         params: { sport: "bike", waypoints: WAYPOINTS }.to_json,
         headers: { "Content-Type" => "application/json" }

    assert_response :unauthorized
    assert_equal "unauthenticated", response.parsed_body.dig("error", "code")
  end

  test "preview errors use the envelope" do
    stub_brouter_no_route
    assert_preview_error :unprocessable_content, "no_route", WAYPOINTS

    stub_brouter_error
    assert_preview_error :bad_gateway, "routing_failed", WAYPOINTS

    assert_preview_error :unprocessable_content, "too_many_waypoints",
                         Array.new(PlannedRoute::MAX_WAYPOINTS + 1) { |i| [ 2.0 + (i * 0.001), 48.0 ] }
    assert_preview_error :unprocessable_content, "invalid_input", [ [ 2.35, 48.85 ] ]
  end

  test "preview rejects an unknown sport" do
    post preview_planned_routes_path(format: :json),
         params: { sport: "swim", waypoints: WAYPOINTS }.to_json, headers: @json

    assert_response :unprocessable_content
    assert_equal "invalid_input", response.parsed_body.dig("error", "code")
  end

  # create

  test "create takes waypoints as an array and answers the route, no redirect" do
    stub_brouter_success

    assert_difference -> { @user.planned_routes.count }, 1 do
      post planned_routes_path(format: :json),
           params: { planned_route: { name: "Nouvelle", sport: "bike", visibility: "private", waypoints: WAYPOINTS } }.to_json,
           headers: @json
    end

    assert_response :created
    route = @user.planned_routes.find_by!(name: "Nouvelle")
    assert_equal WAYPOINTS, route.waypoints
    assert_equal route.id, response.parsed_body["id"]
    assert_golden "planned_route_create", response.parsed_body.merge("id" => 1)
  end

  test "create without a bearer is 401" do
    post planned_routes_path(format: :json),
         params: { planned_route: { name: "X", sport: "bike", waypoints: WAYPOINTS } }.to_json,
         headers: { "Content-Type" => "application/json" }

    assert_response :unauthorized
  end

  test "create validation errors are validation_failed with fields" do
    stub_brouter_success

    post planned_routes_path(format: :json),
         params: { planned_route: { name: "", sport: "bike", waypoints: WAYPOINTS } }.to_json, headers: @json

    assert_response :unprocessable_content
    assert_equal "validation_failed", response.parsed_body.dig("error", "code")
    assert_includes response.parsed_body.dig("error", "fields", "name"), "blank"
  end

  test "create with malformed waypoints is validation_failed" do
    post planned_routes_path(format: :json),
         params: { planned_route: { name: "X", sport: "bike", waypoints: "nope" } }.to_json, headers: @json

    assert_response :unprocessable_content
    assert_includes response.parsed_body.dig("error", "fields", "waypoints"), "too_short"
  end

  test "create with no route is a no_route error" do
    stub_brouter_no_route

    post planned_routes_path(format: :json),
         params: { planned_route: { name: "X", sport: "bike", waypoints: WAYPOINTS } }.to_json, headers: @json

    assert_response :unprocessable_content
    assert_equal "no_route", response.parsed_body.dig("error", "code")
  end

  test "create when BRouter is down is 502 routing_failed" do
    stub_brouter_error

    post planned_routes_path(format: :json),
         params: { planned_route: { name: "X", sport: "bike", waypoints: WAYPOINTS } }.to_json, headers: @json

    assert_response :bad_gateway
    assert_equal "routing_failed", response.parsed_body.dig("error", "code")
  end

  test "BRouter open and read timeouts are 502 routing_failed" do
    [ Net::OpenTimeout, Net::ReadTimeout ].each do |timeout|
      stub_request(:get, %r{\Ahttps://brouter\.de/brouter}).to_raise(timeout)

      post preview_planned_routes_path(format: :json),
           params: { sport: "bike", waypoints: WAYPOINTS }.to_json, headers: @json
      assert_error :bad_gateway, "routing_failed"

      post planned_routes_path(format: :json),
           params: { planned_route: { name: "X", sport: "bike", waypoints: WAYPOINTS } }.to_json, headers: @json
      assert_error :bad_gateway, "routing_failed"
    end
  end

  # update

  test "update renames without re-routing" do
    stub_brouter_error
    route = planned_routes(:one)

    patch planned_route_path(route, format: :json),
          params: { planned_route: { name: "Renommée" } }.to_json, headers: @json

    assert_response :success
    assert_equal "Renommée", response.parsed_body["name"]
    assert_equal "Renommée", route.reload.name
  end

  test "update re-routes when waypoints change" do
    stub_brouter_success
    route = planned_routes(:one)
    new_waypoints = [ [ 2.1, 48.1 ], [ 2.2, 48.2 ], [ 2.3, 48.3 ] ]

    patch planned_route_path(route, format: :json),
          params: { planned_route: { waypoints: new_waypoints } }.to_json, headers: @json

    assert_response :success
    assert_equal new_waypoints, route.reload.waypoints
    assert_equal 1234, response.parsed_body["distance_meters"]
  end

  test "update of another user's route is 404" do
    patch planned_route_path(planned_routes(:shareable), format: :json),
          params: { planned_route: { name: "Piratée" } }.to_json, headers: @json

    assert_response :not_found
    assert_equal "not_found", response.parsed_body.dig("error", "code")
  end

  test "update without a bearer is 401" do
    patch planned_route_path(planned_routes(:one), format: :json),
          params: { planned_route: { name: "X" } }.to_json, headers: { "Content-Type" => "application/json" }

    assert_response :unauthorized
  end

  # copy

  test "copy answers the new route like create, no redirect" do
    stub_brouter_success
    route = planned_routes(:one)
    new_waypoints = [ [ 2.1, 48.1 ], [ 2.2, 48.2 ], [ 2.3, 48.3 ] ]

    assert_difference -> { @user.planned_routes.count }, 1 do
      post copy_planned_route_path(route, format: :json),
           params: { planned_route: { waypoints: new_waypoints } }.to_json, headers: @json
    end

    assert_response :created
    copy = @user.planned_routes.find(response.parsed_body["id"])
    assert_not_equal route.id, copy.id
    assert_equal new_waypoints, copy.waypoints
    assert_golden "planned_route_copy", response.parsed_body.merge("id" => 1)
  end

  test "copy errors use the envelope" do
    route = planned_routes(:one)

    post copy_planned_route_path(route, format: :json),
         params: { planned_route: { name: "" } }.to_json, headers: @json
    assert_error :unprocessable_content, "validation_failed"
    assert_includes response.parsed_body.dig("error", "fields", "name"), "blank"

    stub_brouter_error
    post copy_planned_route_path(route, format: :json),
         params: { planned_route: { name: "X" } }.to_json, headers: @json
    assert_error :bad_gateway, "routing_failed"

    post copy_planned_route_path(planned_routes(:shareable), format: :json),
         params: { planned_route: { name: "X" } }.to_json, headers: @json
    assert_error :not_found, "not_found"
  end

  # show

  test "show carries what the editor needs to open without BRouter" do
    route = planned_routes(:one)
    route.update_columns(
      path: "LINESTRING(2.3522 48.8566, 2.39 48.85, 2.4322 48.8366)",
      elevation_samples: [ [ 0, 35.0 ], [ 6000, 60.0 ], [ 12500, 40.0 ] ]
    )

    get planned_route_path(route, format: :json), headers: @headers

    assert_response :success
    assert_golden "planned_route_show"
  end

  test "show of a route without a path has empty coordinates" do
    get planned_route_path(planned_routes(:one), format: :json), headers: @headers

    assert_response :success
    assert_equal [], response.parsed_body["coordinates"]
  end

  test "show of another user's route is 404" do
    get planned_route_path(planned_routes(:shareable), format: :json), headers: @headers

    assert_response :not_found
    assert_equal "not_found", response.parsed_body.dig("error", "code")
  end

  test "show without a bearer is 401" do
    get planned_route_path(planned_routes(:one), format: :json)

    assert_response :unauthorized
  end

  # destroy

  test "destroy is 204" do
    assert_difference -> { @user.planned_routes.count }, -1 do
      delete planned_route_path(planned_routes(:one), format: :json), headers: @headers
    end

    assert_response :no_content
  end

  # import_gpx

  test "import_gpx" do
    post import_gpx_planned_routes_path(format: :json),
         params: { gpx_source: file_fixture_upload("gpx/route_no_time.gpx") }, headers: @headers

    assert_response :success
    assert_golden "planned_route_import_gpx"
  end

  test "import_gpx errors use the envelope" do
    post import_gpx_planned_routes_path(format: :json), headers: @headers
    assert_error :unprocessable_content, "gpx_missing"

    post import_gpx_planned_routes_path(format: :json),
         params: { gpx_source: file_fixture_upload("gpx/empty.gpx") }, headers: @headers
    assert_error :unprocessable_content, "gpx_no_points"

    post import_gpx_planned_routes_path(format: :json),
         params: { gpx_source: Rack::Test::UploadedFile.new(StringIO.new("x"), "text/plain", original_filename: "a.txt") },
         headers: @headers
    assert_error :unprocessable_content, "gpx_invalid_type"

    post import_gpx_planned_routes_path(format: :json),
         params: { gpx_source: Rack::Test::UploadedFile.new(StringIO.new("not xml"), "application/gpx+xml", original_filename: "a.gpx") },
         headers: @headers
    assert_error :unprocessable_content, "gpx_unreadable"
  end

  test "import_gpx rejects an oversized file" do
    big = Rack::Test::UploadedFile.new(StringIO.new("x" * (PlannedRoutesController::MAX_GPX_BYTES + 1)),
                                       "application/gpx+xml", original_filename: "big.gpx")

    post import_gpx_planned_routes_path(format: :json), params: { gpx_source: big }, headers: @headers

    assert_error :content_too_large, "gpx_too_large"
  end

  test "import_gpx without a bearer is 401" do
    post import_gpx_planned_routes_path(format: :json),
         params: { gpx_source: file_fixture_upload("gpx/route_no_time.gpx") }

    assert_response :unauthorized
  end

  private

  def assert_error(status, code)
    assert_response status
    assert_equal code, response.parsed_body.dig("error", "code")
    assert_predicate response.parsed_body.dig("error", "message"), :present?
  end

  def assert_preview_error(status, code, waypoints)
    post preview_planned_routes_path(format: :json),
         params: { sport: "bike", waypoints: waypoints }.to_json, headers: @json
    assert_error status, code
  end

  def stub_brouter_success
    stub_brouter do |waypoints:, profile:|
      BRouterClient::Route.new(coordinates: waypoints.dup, elevations: waypoints.each_index.map { |i| 10.0 * (i + 1) },
                               distance_meters: 1234, elevation_gain_meters: 42)
    end
  end

  def stub_brouter_no_route = stub_brouter { |**_| raise BRouterClient::NoRouteFound, "no track found" }
  def stub_brouter_error = stub_brouter { |**_| raise BRouterClient::Error, "boom" }

  def stub_brouter(&route)
    client = Object.new
    client.define_singleton_method(:route, &route)
    BRouterClient.define_singleton_method(:new) { client }
  end

  def restore_brouter_client_new
    return unless BRouterClient.singleton_class.instance_methods(false).include?(:new)
    BRouterClient.singleton_class.remove_method(:new)
  end
end
