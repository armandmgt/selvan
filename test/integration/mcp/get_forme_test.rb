require "test_helper"

class Mcp::GetFormeTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @session = sessions(:assistant_read)
    @user.activities.update_all(effort_score: nil)
    travel_to Time.utc(2026, 3, 31, 12, 0)
  end

  test "returns today's figures, the daily series and the unscored count, as the web computes them" do
    scored(Time.utc(2026, 3, 30, 17, 0), 100)
    scored(Time.utc(2026, 3, 31, 7, 0), 40)

    forme = mcp_call("get_forme", session: @session).fetch("structuredContent")
    expected = Forme.new(@user)

    assert_equal "3m", forme["window"]
    assert_equal({ "date" => "2026-03-31", "fitness" => expected.current.fitness.round(1),
                   "fatigue" => expected.current.fatigue.round(1), "form" => expected.current.form.round(1) },
                 forme["today"])
    day = forme["days"].find { it["date"] == "2026-03-30" }
    assert_equal 100, day["load"]
    assert_in_delta 100.0 / 42, day["fitness"], 0.05
    assert_in_delta 100.0 / 7, day["fatigue"], 0.05
    assert_equal 0, forme["days"].first["load"]
    assert_equal expected.unscored_activities_count, forme["unscored_activities_count"]
  end

  test "the series covers each day of the window, ending today" do
    { "3m" => "2026-01-01", "6m" => "2025-10-01", "1y" => "2025-04-01" }.each do |window, first_day|
      days = mcp_call("get_forme", { window: }, session: @session).dig("structuredContent", "days")

      assert_equal first_day, days.first["date"], window
      assert_equal "2026-03-31", days.last["date"], window
      assert_equal (Date.parse("2026-03-31") - Date.parse(first_day)).to_i + 1, days.size, window
    end
  end

  test "counts the window's unscored activities" do
    @user.activities.create!(name: "Sans score", sport: :bike, start_time: 2.days.ago, end_time: 2.days.ago + 1.hour,
                             location: "Paris", active_time: "PT3600S")

    forme = mcp_call("get_forme", session: @session).fetch("structuredContent")

    assert_operator forme["unscored_activities_count"], :>=, 1
    assert_equal Forme.new(@user).unscored_activities_count, forme["unscored_activities_count"]
  end

  test "another rider's scores don't move the curve" do
    activities(:two).update_columns(effort_score: 500, start_time: 1.day.ago)

    forme = mcp_call("get_forme", session: @session).fetch("structuredContent")

    assert forme["days"].all? { it["load"].zero? }
  end

  test "an unknown window is refused by the input schema" do
    mcp_post mcp_modern_body("tools/call", name: "get_forme", arguments: { window: "2w" }), session: @session,
             headers: { "Mcp-Method" => "tools/call", "Mcp-Name" => "get_forme" }

    body = response.parsed_body
    assert(body["error"] || body.dig("result", "isError"), "window 2w should be refused")
  end

  test "declares a strict, read-only tool" do
    tool = listed_tool("get_forme")

    assert_equal true, tool.dig("annotations", "readOnlyHint")
    assert_equal %w[3m 6m 1y], tool.dig("inputSchema", "properties", "window", "enum")
    schema = tool.fetch("outputSchema")
    assert_equal false, schema["additionalProperties"]
    assert_equal schema["properties"].keys.sort, schema["required"].sort
  end

  private
    def scored(start_time, score)
      @user.activities.create!(name: "Score", sport: :bike, start_time:, end_time: start_time + 1.hour,
                               location: "Paris", active_time: "PT3600S", effort_score: score)
    end

    def listed_tool(name)
      mcp_post mcp_modern_body("tools/list"), session: @session, headers: { "Mcp-Method" => "tools/list" }
      response.parsed_body.dig("result", "tools").find { it["name"] == name }
    end
end
