require "test_helper"

class Mcp::ListActivitiesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @session = sessions(:assistant_read)
  end

  test "lists the rider's activities newest first as summaries" do
    page = mcp_call("list_activities", session: @session).fetch("structuredContent")

    expected = @user.activities.order(start_time: :desc, id: :desc).first(30).map(&:id)
    assert_equal expected, page["activities"].pluck("id")
    assert_nil page["next_cursor"]
  end

  test "a summary carries the activity's figures in SI units" do
    ride = activities(:this_week_ride)
    ride.update!(visibility: "public")
    ride.activity_data_points.create!(recorded_at: ride.start_time, power: 180, heart_rate: 140)
    ride.activity_data_points.create!(recorded_at: ride.start_time + 1, power: 184, heart_rate: 142)
    ride.activity_data_points.create!(recorded_at: ride.start_time + 2)

    summary = mcp_call("list_activities", session: @session).fetch("structuredContent")["activities"]
      .find { it["id"] == ride.id }

    assert_equal({
      "id" => ride.id,
      "name" => "Sortie de la semaine",
      "sport" => "bike",
      "start_time" => ride.start_time.in_time_zone("Europe/Paris").iso8601,
      "distance_m" => 30_000.0,
      "moving_time_s" => 3_600,
      "elapsed_time_s" => 3_600,
      "elevation_gain_m" => 300.0,
      "avg_speed_mps" => 8.333,
      "avg_power_w" => 182,
      "avg_heart_rate_bpm" => 141,
      "location" => "Paris",
      "visibility" => "public"
    }, summary)
    assert_match(/[+-]\d\d:\d\d\z/, summary["start_time"])
  end

  test "pages with an opaque cursor" do
    ids = @user.activities.order(start_time: :desc, id: :desc).pluck(:id)

    first = mcp_call("list_activities", { limit: 2 }, session: @session).fetch("structuredContent")
    assert_equal ids.first(2), first["activities"].pluck("id")
    assert_kind_of String, first["next_cursor"]

    second = mcp_call("list_activities", { limit: 2, cursor: first["next_cursor"] }, session: @session)
      .fetch("structuredContent")
    assert_equal ids[2, 2], second["activities"].pluck("id")
  end

  test "caps a page at 30" do
    create_rides(31)

    page = mcp_call("list_activities", { limit: 30 }, session: @session).fetch("structuredContent")

    assert_equal 30, page["activities"].size
    assert_not_nil page["next_cursor"]
  end

  test "the last page has no cursor" do
    count = @user.activities.count

    page = mcp_call("list_activities", { limit: count }, session: @session).fetch("structuredContent")

    assert_equal count, page["activities"].size
    assert_nil page["next_cursor"]
  end

  test "a cursor it didn't hand out is validation_failed" do
    forged = Base64.urlsafe_encode64(%w[nope nope].to_json, padding: false)

    [ "garbage", forged ].each do |cursor|
      result = mcp_call("list_activities", { cursor: }, session: @session)

      assert result["isError"], cursor
      assert_equal "validation_failed", result.dig("structuredContent", "code")
    end
  end

  test "leaves out another rider's activities" do
    other = activities(:two)

    mcp_call("list_activities", session: @session)

    assert_not_includes response.parsed_body.dig("result", "structuredContent", "activities").pluck("id"), other.id
    assert_not_includes response.body, other.name
  end

  test "declares a strict, read-only tool" do
    tool = listed_tool("list_activities")

    assert_equal true, tool.dig("annotations", "readOnlyHint")
    summary = tool.dig("outputSchema", "properties", "activities", "items")
    assert_equal false, summary["additionalProperties"]
    assert_equal summary["properties"].keys.sort, summary["required"].sort
    assert_includes tool["description"], "gravel_ride"
  end

  private
    def create_rides(count)
      count.times do |index|
        @user.activities.create!(name: "Sortie #{index}", sport: :bike, start_time: index.days.ago,
                                 end_time: index.days.ago + 1.hour, location: "Paris", active_time: "PT3600S")
      end
    end

    def listed_tool(name)
      mcp_post mcp_modern_body("tools/list"), session: @session, headers: { "Mcp-Method" => "tools/list" }
      response.parsed_body.dig("result", "tools").find { it["name"] == name }
    end
end
