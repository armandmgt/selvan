require "test_helper"

class Mcp::GetActivityTest < ActionDispatch::IntegrationTest
  SEGMENT_ID = 9_111

  setup do
    @user = users(:one)
    @user.update_columns(max_heart_rate: 190, ftp: 250)
    @session = sessions(:assistant_read)
  end

  test "returns the summary, description, gear, effort score and zones" do
    activity = build_activity(points: 120, gear_id: gears(:road_bike).id, description: "Super sortie",
                              effort_score: 87.5, effort_score_source: "heart_rate", normalized_power: 180.0)

    detail = get_activity(activity.id)

    assert_equal activity.id, detail["id"]
    assert_equal "Sortie test", detail["name"]
    assert_equal 120, detail["moving_time_s"]
    assert_equal 120, detail["elapsed_time_s"]
    assert_equal 5_000.0, detail["distance_m"]
    assert_equal "Super sortie", detail["description"]
    assert_equal({ "id" => gears(:road_bike).id, "name" => "Vélo de course", "kind" => "bike" }, detail["gear"])
    assert_equal({ "value" => 87.5, "band" => nil, "source" => "heart_rate" }, detail["effort_score"])
    assert_equal (1..5).to_a, detail["heart_rate_zones"].pluck("zone")
    assert_equal %w[max_bpm min_bpm percent time_s zone], detail["heart_rate_zones"].first.keys.sort
    assert_equal 119, detail["heart_rate_zones"].sum { it["time_s"] }
    assert_equal (1..7).to_a, detail["power_zones"].pluck("zone")
    assert_equal %w[max_w min_w percent time_s zone], detail["power_zones"].first.keys.sort
  end

  test "drops the app plumbing and leaves the path out unless asked" do
    detail = get_activity(build_activity(points: 30).id)

    %w[map_hidden share_url track path].each { |key| assert_not detail.key?(key), "#{key} should be absent" }
  end

  test "a rider without thresholds gets null zones, and no gear or score is null" do
    @user.update_columns(max_heart_rate: nil, ftp: nil)

    detail = get_activity(build_activity(points: 30).id)

    assert_nil detail["heart_rate_zones"]
    assert_nil detail["power_zones"]
    assert_nil detail["gear"]
    assert_nil detail["effort_score"]
  end

  test "best efforts: kept ones only, one measure each, with their rank and offsets" do
    activity = build_activity(points: 120)
    activity.best_efforts.create!(distance: "20k", elapsed_seconds: 3_000, start_index: 2, end_index: 90)
    activity.best_efforts.create!(distance: "10k", elapsed_seconds: 1_500, rank: 1, start_index: 5, end_index: 60)
    activity.best_efforts.create!(distance: "power_5m", elapsed_seconds: 300, average_power: 210, rank: 2,
                                  start_index: 10, end_index: 100)
    activity.best_efforts.create!(distance: "5k", elapsed_seconds: 700, removed_at: Time.current)

    efforts = get_activity(activity.id)["best_efforts"]

    assert_equal [
      { "distance_m" => 10_000, "elapsed_time_s" => 1_500, "avg_power_w" => nil, "rank" => 1, "start_s" => 5, "end_s" => 60 },
      { "distance_m" => 20_000, "elapsed_time_s" => 3_000, "avg_power_w" => nil, "rank" => nil, "start_s" => 2, "end_s" => 90 },
      { "duration_s" => 300, "elapsed_time_s" => 300, "avg_power_w" => 210, "rank" => 2, "start_s" => 10, "end_s" => 100 }
    ], efforts
  end

  test "segment efforts carry the segment's name, time and rank, not its id or privacy" do
    activity = build_activity(points: 120)
    Segment.insert_all!([ {
      id: SEGMENT_ID, user_id: @user.id, name: "Montée test", sport_category: "cycling", distance: 800,
      path: "LINESTRING(2.35 48.85, 2.36 48.86)", start_point: "POINT(2.35 48.85)", end_point: "POINT(2.36 48.86)",
      created_at: Time.current, updated_at: Time.current
    } ])
    activity.segment_efforts.create!(segment_id: SEGMENT_ID, elapsed_seconds: 90, rank: 1, start_index: 10, end_index: 50,
                                     private: true)

    assert_equal [ { "name" => "Montée test", "elapsed_time_s" => 90, "rank" => 1, "start_s" => 10, "end_s" => 50 } ],
                 get_activity(activity.id)["segment_efforts"]
  end

  test "path_detail low and high give a simplified path within their budgets" do
    activity = build_activity(points: 3_000, winding: true)

    low = get_activity(activity.id, path_detail: "low")["path"]
    high = get_activity(activity.id, path_detail: "high")["path"]

    assert_operator low.size, :<=, 200
    assert_operator high.size, :<=, 1_000
    assert_operator high.size, :>, low.size
    assert_equal [ 2.35, 48.85, 100 ], low.first
    lng, lat, alt = low.last
    assert_equal [ lng.round(5), lat.round(5) ], [ lng, lat ]
    assert_kind_of Integer, alt
  end

  test "path_detail none leaves the path out" do
    assert_not get_activity(build_activity(points: 30).id, path_detail: "none").key?("path")
  end

  test "an activity without GPS has a null path when one is asked for" do
    assert_nil get_activity(build_activity(points: 30, gps: false).id, path_detail: "low").fetch("path")
  end

  test "an unknown id is not_found" do
    result = mcp_call("get_activity", { id: 0 }, session: @session)

    assert result["isError"]
    assert_equal "not_found", result.dig("structuredContent", "code")
  end

  test "another rider's activity is not_found and leaks nothing" do
    other = activities(:two)

    result = mcp_call("get_activity", { id: other.id }, session: @session)

    assert result["isError"]
    assert_equal "not_found", result.dig("structuredContent", "code")
    assert_not_includes response.body, other.name
  end

  test "declares a strict, read-only tool that steers to the low path" do
    mcp_post mcp_modern_body("tools/list"), session: @session, headers: { "Mcp-Method" => "tools/list" }
    tool = response.parsed_body.dig("result", "tools").find { it["name"] == "get_activity" }

    assert_equal true, tool.dig("annotations", "readOnlyHint")
    assert_equal %w[none low high], tool.dig("inputSchema", "properties", "path_detail", "enum")
    assert_includes tool["description"], "low"
    assert_equal false, tool.dig("outputSchema", "additionalProperties")
  end

  private
    def get_activity(id, **arguments)
      mcp_call("get_activity", { id:, **arguments }, session: @session).fetch("structuredContent")
    end

    def build_activity(points:, gps: true, winding: false, **attrs)
      start = Time.utc(2026, 1, 10, 8, 0, 0)
      coordinates = points.times.map do |i|
        winding ? [ 2.35 + i * 0.0002, 48.85 + Math.sin(i / 25.0) * 0.005 ] : [ 2.35 + i * 0.00005, 48.85 + i * 0.00003 ]
      end
      activity = @user.activities.create!(
        name: "Sortie test", sport: "bike", start_time: start, end_time: start + points, location: "Paris",
        active_time: "PT#{points}S", distance: 5_000, total_elevation_gain: 120, **attrs
      )
      ActivityDataPoint.insert_all!(points.times.map do |i|
        { activity_id: activity.id, recorded_at: start + i, created_at: start, updated_at: start, altitude: 100 + (i % 50),
          location: gps ? "POINT(#{coordinates[i].join(' ')})" : nil,
          speed: 5 + (i % 7) * 0.5, cadence: 80 + i % 10, power: 150 + (i % 20) * 5, heart_rate: 120 + (i % 60) }
      end)
      activity
    end
end
