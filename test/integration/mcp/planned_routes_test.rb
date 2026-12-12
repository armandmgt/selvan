require "test_helper"

class Mcp::PlannedRoutesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @session = sessions(:assistant_read)
    @route = planned_routes(:one)
  end

  test "list_planned_routes returns the rider's routes, newest first, as summaries" do
    newer = create_route(name: "Col de la Madeleine", tags: %w[Alpes Col], created_at: 1.minute.from_now)

    routes = list_routes

    assert_equal [ newer.id, @route.id ], routes.pluck("id")
    assert_equal({ "id" => @route.id, "name" => "Boucle Vincennes", "sport" => "bike", "distance_m" => 12_500.0,
                   "elevation_gain_m" => 75.0, "tags" => [] }, routes.last)
    assert_equal %w[Alpes Col], routes.first["tags"]
  end

  test "list_planned_routes filters on every tag given, ignoring case, like the web" do
    alpine = create_route(name: "Galibier", tags: %w[Alpes Col])
    create_route(name: "Plaine", tags: %w[Alpes])

    assert_equal [ alpine.id ], list_routes(tags: %w[alpes col]).pluck("id")
    assert_equal 2, list_routes(tags: %w[Alpes]).size
    assert_empty list_routes(tags: %w[Pyrénées])
  end

  test "list_planned_routes leaves out another rider's routes" do
    assert_not_includes list_routes.pluck("id"), planned_routes(:shareable).id
    assert_not_includes response.body, "Boucle partagée"
  end

  test "get_planned_route returns the summary with waypoints and visibility, without the stored geometry" do
    route = get_route(@route.id)

    assert_equal({ "id" => @route.id, "name" => "Boucle Vincennes", "sport" => "bike", "distance_m" => 12_500.0,
                   "elevation_gain_m" => 75.0, "tags" => [], "visibility" => "private", "share_url" => nil,
                   "waypoints" => [ [ 2.3522, 48.8566 ], [ 2.4322, 48.8366 ] ] }, route)
    %w[coordinates elevation_samples path].each { |key| assert_not route.key?(key), "#{key} should be absent" }
  end

  test "get_planned_route has a share url only when the route is shareable" do
    @route.update!(visibility: "shareable")

    share_url = get_route(@route.id)["share_url"]

    assert_match %r{\Ahttps://www\.example\.com/r/}, share_url
    token = share_url.split("/").last
    assert_equal @route, PlannedRoute.find_signed(token, purpose: :share)
  end

  test "get_planned_route path_detail gives a simplified path with altitude from the elevation samples" do
    coordinates = 3_000.times.map { |i| [ 2.35 + i * 0.0002, 48.85 + Math.sin(i / 25.0) * 0.005 ] }
    @route.update_columns(
      path: "LINESTRING(#{coordinates.map { it.join(' ') }.join(', ')})",
      elevation_samples: coordinates.each_index.map { |i| [ i * 10, 100.4 + (i % 50) ] }
    )

    low = get_route(@route.id, path_detail: "low")["path"]
    high = get_route(@route.id, path_detail: "high")["path"]

    assert_operator low.size, :<=, 200
    assert_operator high.size, :<=, 1_000
    assert_operator high.size, :>, low.size
    assert_equal [ 2.35, 48.85, 100 ], low.first
    assert_not get_route(@route.id, path_detail: "none").key?("path")
  end

  test "get_planned_route path without elevation samples has null altitudes, and a route without a path is null" do
    @route.update_columns(path: "LINESTRING(2.35 48.85, 2.36 48.86)", elevation_samples: nil)
    assert_equal [ [ 2.35, 48.85, nil ], [ 2.36, 48.86, nil ] ], get_route(@route.id, path_detail: "low")["path"]

    @route.update_columns(path: nil)
    assert_nil get_route(@route.id, path_detail: "low").fetch("path")
  end

  test "get_planned_route with an unknown id is not_found" do
    result = mcp_call("get_planned_route", { id: 0 }, session: @session)

    assert result["isError"]
    assert_equal "not_found", result.dig("structuredContent", "code")
  end

  test "get_planned_route with another rider's route is not_found and leaks nothing" do
    other = planned_routes(:shareable)

    result = mcp_call("get_planned_route", { id: other.id }, session: @session)

    assert result["isError"]
    assert_equal "not_found", result.dig("structuredContent", "code")
    assert_not_includes response.body, other.name
  end

  test "both tools are strict and read-only" do
    mcp_post mcp_modern_body("tools/list"), session: @session, headers: { "Mcp-Method" => "tools/list" }
    tools = response.parsed_body.dig("result", "tools").index_by { it["name"] }

    list, get = tools.values_at("list_planned_routes", "get_planned_route")
    [ list, get ].each { assert_equal true, it.dig("annotations", "readOnlyHint") }
    summary = list.dig("outputSchema", "properties", "planned_routes", "items")
    [ list["outputSchema"], summary ].each do |schema|
      assert_equal false, schema["additionalProperties"]
      assert_equal schema["properties"].keys.sort, schema["required"].sort
    end
    assert_equal false, get.dig("outputSchema", "additionalProperties")
    assert_equal %w[none low high], get.dig("inputSchema", "properties", "path_detail", "enum")
  end

  private
    def list_routes(**arguments)
      mcp_call("list_planned_routes", arguments, session: @session).dig("structuredContent", "planned_routes")
    end

    def get_route(id, **arguments)
      mcp_call("get_planned_route", { id:, **arguments }, session: @session).fetch("structuredContent")
    end

    def create_route(**attributes)
      @user.planned_routes.create!(sport: "bike", waypoints: [ [ 6.4, 45.1 ], [ 6.41, 45.06 ] ], distance_meters: 20_000,
                                   elevation_gain_meters: 1_200, **attributes)
    end
end
