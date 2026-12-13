require "test_helper"

class Mcp::PlannedRouteWritesTest < ActionDispatch::IntegrationTest
  BROUTER = %r{\Ahttps://brouter\.de/brouter}
  WAYPOINTS = [ [ 6.4, 45.1 ], [ 6.41, 45.06 ] ].freeze

  setup do
    @user = users(:one)
    @session = sessions(:assistant_write)
    @route = planned_routes(:one)
  end

  test "create_planned_route routes through BRouter and saves a private route" do
    brouter = stub_brouter_success

    result = nil
    assert_difference -> { @user.planned_routes.count }, 1 do
      result = mcp_call("create_planned_route", { name: "Galibier", sport: "gravel_ride", waypoints: WAYPOINTS,
                                                  tags: [ "Alpes", " col " ] }, session: @session)
    end

    assert_not result["isError"]
    assert_requested brouter
    route = @user.planned_routes.find_by!(name: "Galibier")
    assert_equal "private", route.visibility
    assert_equal "trekking", route.routing_profile
    assert_equal({ "id" => route.id, "name" => "Galibier", "sport" => "gravel_ride", "distance_m" => 1234.0,
                   "elevation_gain_m" => 42.0, "tags" => %w[Alpes col], "visibility" => "private", "share_url" => nil,
                   "waypoints" => WAYPOINTS, "url" => "https://www.example.com/planned_routes/#{route.id}" },
                 result["structuredContent"])
  end

  test "update_planned_route re-routes when the waypoints change" do
    brouter = stub_brouter_success
    waypoints = [ [ 2.35, 48.85 ], [ 2.4, 48.84 ], [ 2.45, 48.83 ] ]

    result = mcp_call("update_planned_route", { id: @route.id, waypoints: }, session: @session)

    assert_not result["isError"]
    assert_requested brouter
    assert_equal waypoints, @route.reload.waypoints
    assert_equal 1234, @route.distance_meters
    assert_equal({ "id" => @route.id, "name" => "Boucle Vincennes", "sport" => "bike", "distance_m" => 1234.0,
                   "elevation_gain_m" => 42.0, "tags" => [], "visibility" => "private", "share_url" => nil,
                   "waypoints" => waypoints, "url" => "https://www.example.com/planned_routes/#{@route.id}" },
                 result["structuredContent"])
  end

  test "update_planned_route re-routes when the sport changes" do
    brouter = stub_brouter_success

    mcp_call("update_planned_route", { id: @route.id, sport: "hike" }, session: @session)

    assert_requested brouter
    assert_equal "hike", @route.reload.sport
  end

  test "a rename doesn't call BRouter or change anything else" do
    stub_request(:get, BROUTER).to_raise("BRouter should not be called")

    result = mcp_call("update_planned_route", { id: @route.id, name: "Tour du lac" }, session: @session)

    assert_not result["isError"]
    @route.reload
    assert_equal "Tour du lac", @route.name
    assert_equal 12_500, @route.distance_meters
    assert_equal "bike", @route.sport
  end

  test "sending the same waypoints and sport doesn't call BRouter" do
    stub_request(:get, BROUTER).to_raise("BRouter should not be called")

    result = mcp_call("update_planned_route", { id: @route.id, sport: @route.sport, waypoints: @route.waypoints },
                      session: @session)

    assert_not result["isError"]
  end

  test "tags omitted keep them, [] clears them, a list replaces them" do
    @route.update!(tags: %w[Alpes Col])

    mcp_call("update_planned_route", { id: @route.id, name: "Renommée" }, session: @session)
    assert_equal %w[Alpes Col], @route.reload.tags

    mcp_call("update_planned_route", { id: @route.id, tags: [ "Plat", "plat" ] }, session: @session)
    assert_equal %w[Plat], @route.reload.tags

    mcp_call("update_planned_route", { id: @route.id, tags: [] }, session: @session)
    assert_equal [], @route.reload.tags
  end

  test "an invalid create is validation_failed with fields, and saves nothing" do
    stub_request(:get, BROUTER).to_raise("BRouter should not be called")

    result = nil
    assert_no_difference -> { PlannedRoute.count } do
      result = mcp_call("create_planned_route", { name: "", sport: "bike", waypoints: WAYPOINTS,
                                                  tags: Array.new(11) { "tag#{it}" } }, session: @session)
    end

    assert_error "validation_failed", result
    assert_equal({ "name" => [ "blank" ], "tags" => [ "too_many" ] }, result.dig("structuredContent", "fields"))
  end

  test "an invalid update is validation_failed and leaves the route as it was" do
    result = mcp_call("update_planned_route", { id: @route.id, name: "Nouveau", waypoints: [ [ 200, 48.85 ], [ 2.4, 48.84 ] ] },
                      session: @session)

    assert_error "validation_failed", result
    assert_equal({ "waypoints" => [ "invalid" ] }, result.dig("structuredContent", "fields"))
    assert_equal "Boucle Vincennes", @route.reload.name
  end

  test "no_route says a waypoint is probably off the network, and saves nothing" do
    stub_request(:get, BROUTER).to_return(status: 400, body: "no track found at pass=0")

    assert_no_difference -> { PlannedRoute.count } do
      result = mcp_call("create_planned_route", { name: "Galibier", sport: "bike", waypoints: WAYPOINTS }, session: @session)

      assert_error "no_route", result
      assert_match(/off the network/i, result.dig("structuredContent", "message"))
    end

    assert_error "no_route", mcp_call("update_planned_route", { id: @route.id, name: "Nouveau", sport: "run" }, session: @session)
    assert_equal [ "Boucle Vincennes", "bike" ], @route.reload.values_at(:name, :sport)
  end

  test "a BRouter failure is routing_failed, and saves nothing" do
    stub_request(:get, BROUTER).to_timeout

    assert_no_difference -> { PlannedRoute.count } do
      result = mcp_call("create_planned_route", { name: "Galibier", sport: "bike", waypoints: WAYPOINTS }, session: @session)

      assert_error "routing_failed", result
      assert_match(/try again later/i, result.dig("structuredContent", "message"))
    end

    assert_error "routing_failed", mcp_call("update_planned_route", { id: @route.id, waypoints: WAYPOINTS }, session: @session)
    assert_not_equal WAYPOINTS, @route.reload.waypoints
  end

  test "updating another rider's route is not_found and changes nothing" do
    other = planned_routes(:shareable)

    result = mcp_call("update_planned_route", { id: other.id, name: "Volée" }, session: @session)

    assert_error "not_found", result
    assert_not_equal "Volée", other.reload.name
    assert_not_includes response.body, other.name
  end

  test "the 41st routing in 10 minutes is rate_limited without calling BRouter; renames don't count" do
    brouter = stub_brouter_success

    with_counting_cache do
      20.times { mcp_call("create_planned_route", { name: "Boucle", sport: "bike", waypoints: WAYPOINTS }, session: @session) }
      20.times do |i|
        mcp_call("update_planned_route", { id: @route.id, waypoints: [ [ 2.35, 48.85 ], [ 2.4 + i * 0.001, 48.84 ] ] }, session: @session)
      end
      assert_not mcp_call("update_planned_route", { id: @route.id, name: "Renommée" }, session: @session)["isError"]

      result = nil
      assert_no_difference -> { PlannedRoute.count } do
        result = mcp_call("create_planned_route", { name: "Boucle", sport: "bike", waypoints: WAYPOINTS }, session: @session)
      end

      assert_error "rate_limited", result
      assert_match(/retry after \d+ seconds/i, result.dig("structuredContent", "message"))
      assert_error "rate_limited", mcp_call("update_planned_route", { id: @route.id, sport: "run" }, session: @session)
      assert_requested brouter, times: 40
    end
  end

  test "a read-only session lists no write tools; a write session lists both" do
    assert_equal %w[get_athlete list_activities get_activity get_activity_streams get_forme list_gear
                    list_planned_routes get_planned_route search_places], tool_names(sessions(:assistant_read))
    assert_equal %w[get_athlete list_activities get_activity get_activity_streams get_forme list_gear
                    list_planned_routes get_planned_route search_places create_planned_route update_planned_route],
                 tool_names(@session)
  end

  test "a read-only session calling update_planned_route is refused with insufficient_scope" do
    mcp_post mcp_modern_body("tools/call", name: "update_planned_route", arguments: { id: @route.id, name: "Volée" }),
             session: sessions(:assistant_read), headers: { "Mcp-Method" => "tools/call", "Mcp-Name" => "update_planned_route" }

    assert_response :forbidden
    assert_includes response.headers["WWW-Authenticate"], %(error="insufficient_scope")
    assert_equal "Boucle Vincennes", @route.reload.name
  end

  test "the write tools' annotations and schemas" do
    mcp_post mcp_modern_body("tools/list"), session: @session, headers: { "Mcp-Method" => "tools/list" }
    tools = response.parsed_body.dig("result", "tools").index_by { it["name"] }
    create, update = tools.values_at("create_planned_route", "update_planned_route")

    [ create, update ].each do |tool|
      assert_equal false, tool.dig("annotations", "readOnlyHint")
      assert_equal false, tool.dig("annotations", "destructiveHint")
      assert_equal PlannedRoute::ROUTABLE_SPORTS.map(&:to_s), tool.dig("inputSchema", "properties", "sport", "enum")
      assert_equal [ 2, 100 ], tool.dig("inputSchema", "properties", "waypoints").values_at("minItems", "maxItems")
      assert_equal false, tool.dig("outputSchema", "additionalProperties")
      assert_equal tool.dig("outputSchema", "properties").keys.sort, tool.dig("outputSchema", "required").sort
    end
    assert_equal true, update.dig("annotations", "idempotentHint")
    assert_equal %w[name sport waypoints], create.dig("inputSchema", "required")
    assert_equal %w[id], update.dig("inputSchema", "required")
  end

  private
    def stub_brouter_success
      stub_request(:get, BROUTER).to_return do |request|
        lonlats = Rack::Utils.parse_query(request.uri.query)["lonlats"].split("|").map { it.split(",").map(&:to_f) }
        coordinates = lonlats.each_with_index.map { |(lng, lat), i| [ lng, lat, 10.0 * (i + 1) ] }
        { status: 200, body: { type: "FeatureCollection", features: [ {
          type: "Feature", properties: { "track-length" => "1234", "filtered ascend" => "42" },
          geometry: { type: "LineString", coordinates: coordinates }
        } ] }.to_json }
      end
    end

    def tool_names(session)
      mcp_post mcp_modern_body("tools/list"), session: session, headers: { "Mcp-Method" => "tools/list" }
      response.parsed_body.dig("result", "tools").pluck("name")
    end

    def assert_error(code, result)
      assert_equal true, result["isError"]
      assert_equal code, result.dig("structuredContent", "code")
    end

    # The test cache is a null store, which never counts.
    def with_counting_cache
      original = Rails.cache
      Rails.cache = ActiveSupport::Cache::MemoryStore.new
      yield
    ensure
      Rails.cache = original
    end
end
