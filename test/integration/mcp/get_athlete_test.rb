require "test_helper"

class Mcp::GetAthleteTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @session = sessions(:assistant_read)
  end

  test "returns the rider's thresholds and zones" do
    @user.update!(ftp: 250, max_heart_rate: 190)
    twenty_minutes_at(280, user: @user)

    athlete = mcp_call("get_athlete", session: @session).fetch("structuredContent")

    assert_equal 250, athlete["ftp_w"]
    assert_equal 266, athlete["suggested_ftp_w"]
    assert_equal 280, athlete["best_20_min_power_w"]
    assert_equal 190, athlete["max_heart_rate_bpm"]
    assert_equal "Europe/Paris", athlete["time_zone"]
    assert_equal [
      { "zone" => 1, "min_bpm" => 0, "max_bpm" => 114 },
      { "zone" => 2, "min_bpm" => 114, "max_bpm" => 133 },
      { "zone" => 3, "min_bpm" => 133, "max_bpm" => 152 },
      { "zone" => 4, "min_bpm" => 152, "max_bpm" => 171 },
      { "zone" => 5, "min_bpm" => 171, "max_bpm" => nil }
    ], athlete["heart_rate_zones"]
    assert_equal [
      { "zone" => 1, "min_w" => 0, "max_w" => 137.5 },
      { "zone" => 2, "min_w" => 137.5, "max_w" => 187.5 },
      { "zone" => 3, "min_w" => 187.5, "max_w" => 225 },
      { "zone" => 4, "min_w" => 225, "max_w" => 262.5 },
      { "zone" => 5, "min_w" => 262.5, "max_w" => 300 },
      { "zone" => 6, "min_w" => 300, "max_w" => 375 },
      { "zone" => 7, "min_w" => 375, "max_w" => nil }
    ], athlete["power_zones"]
  end

  test "sends the same object as one JSON text block" do
    result = mcp_call("get_athlete", session: @session)

    assert_equal [ "text" ], result["content"].pluck("type")
    assert_equal result["structuredContent"], JSON.parse(result["content"].first["text"])
  end

  test "a rider who set nothing gets nulls, not zeros" do
    athlete = mcp_call("get_athlete", session: @session).fetch("structuredContent")

    assert_equal %w[best_20_min_power_w ftp_w heart_rate_zones max_heart_rate_bpm power_zones suggested_ftp_w],
                 athlete.select { |_key, value| value.nil? }.keys.sort
  end

  test "carries no account data" do
    athlete = mcp_call("get_athlete", session: @session).fetch("structuredContent")

    assert_not_includes response.body, @user.email_address
    assert_not athlete.key?("email_address")
  end

  test "contains none of another rider's values" do
    other = users(:two)
    other.update!(ftp: 317, max_heart_rate: 203)
    twenty_minutes_at(343, user: other)

    mcp_call("get_athlete", session: @session)

    [ other.email_address, "317", "203", "343", other.suggested_ftp.to_s ].each do |value|
      assert_not_includes response.body, value
    end
  end

  test "declares a strict output schema" do
    mcp_post mcp_modern_body("tools/list"), session: @session, headers: { "Mcp-Method" => "tools/list" }

    schema = response.parsed_body.dig("result", "tools").find { it["name"] == "get_athlete" }.fetch("outputSchema")
    assert_equal false, schema["additionalProperties"]
    assert_equal schema["properties"].keys.sort, schema["required"].sort
  end

  private
    def twenty_minutes_at(watts, user:)
      activity = user.activities.create!(name: "Sortie", sport: :bike, start_time: 1.month.ago, end_time: 1.month.ago + 1.hour,
                                         location: "Paris", active_time: "PT3600S")
      activity.best_efforts.create!(distance: "power_20m", elapsed_seconds: 1_200, average_power: watts)
    end
end
