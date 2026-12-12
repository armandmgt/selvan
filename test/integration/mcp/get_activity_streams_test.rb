require "test_helper"

class Mcp::GetActivityStreamsTest < ActionDispatch::IntegrationTest
  KEYS = %w[elapsed_s distance_m altitude_m speed_mps cadence_rpm power_w heart_rate_bpm].freeze

  setup do
    @user = users(:one)
    @session = sessions(:assistant_read)
  end

  test "returns aligned series without coordinates" do
    activity = build_activity(points: 5)

    streams = get_streams(activity.id)

    assert_equal KEYS.sort, streams.keys.sort
    assert_equal [ 0, 1, 2, 3, 4 ], streams["elapsed_s"]
    assert_equal [ 100.0, 101.0, 102.0, 103.0, 104.0 ], streams["altitude_m"]
    assert_equal [ 150.0, 155.0, 160.0, 165.0, 170.0 ], streams["power_w"]
    assert_equal [ 120, 121, 122, 123, 124 ], streams["heart_rate_bpm"]
    assert_equal 0.0, streams["distance_m"].first
    assert_operator streams["distance_m"].last, :>, 0
    assert_not_includes response.body, "48.85"
  end

  test "samples a long activity with one uniform stride to at most 1,000 points" do
    activity = build_activity(points: 2_500)

    streams = get_streams(activity.id)

    assert_equal 834, streams["elapsed_s"].size
    assert_equal [ 3 ], streams["elapsed_s"].each_cons(2).map { |a, b| b - a }.uniq
    KEYS.each { assert_equal streams["elapsed_s"].size, streams[it].size, it }
  end

  test "a missing sensor is null" do
    streams = get_streams(build_activity(points: 3, sensors: false).id)

    %w[speed_mps cadence_rpm power_w heart_rate_bpm].each { assert_equal [ nil, nil, nil ], streams[it], it }
  end

  test "an unknown id is not_found" do
    result = mcp_call("get_activity_streams", { id: 0 }, session: @session)

    assert result["isError"]
    assert_equal "not_found", result.dig("structuredContent", "code")
  end

  test "another rider's activity is not_found" do
    result = mcp_call("get_activity_streams", { id: activities(:two).id }, session: @session)

    assert result["isError"]
    assert_equal "not_found", result.dig("structuredContent", "code")
  end

  test "declares a strict, read-only tool for detailed analysis only" do
    mcp_post mcp_modern_body("tools/list"), session: @session, headers: { "Mcp-Method" => "tools/list" }
    tool = response.parsed_body.dig("result", "tools").find { it["name"] == "get_activity_streams" }

    assert_equal true, tool.dig("annotations", "readOnlyHint")
    assert_includes tool["description"], "detailed analysis"
    assert_equal false, tool.dig("outputSchema", "additionalProperties")
    assert_equal KEYS.sort, tool.dig("outputSchema", "required").sort
  end

  private
    def get_streams(id)
      mcp_call("get_activity_streams", { id: }, session: @session).fetch("structuredContent")
    end

    def build_activity(points:, sensors: true)
      start = Time.utc(2026, 1, 10, 8, 0, 0)
      activity = @user.activities.create!(name: "Sortie test", sport: "bike", start_time: start, end_time: start + points,
                                          location: "Paris", active_time: "PT#{points}S")
      ActivityDataPoint.insert_all!(points.times.map do |i|
        { activity_id: activity.id, recorded_at: start + i, created_at: start, updated_at: start, altitude: 100 + i,
          location: "POINT(#{2.35 + i * 0.00005} #{48.85 + i * 0.00003})",
          speed: sensors ? 5 : nil, cadence: sensors ? 80 : nil, power: sensors ? 150 + i * 5 : nil,
          heart_rate: sensors ? 120 + i : nil }
      end)
      activity
    end
end
