require "test_helper"

class Mcp::ListGearTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @session = sessions(:assistant_read)
    @bike = gears(:road_bike)
  end

  test "lists the rider's active gear with its total distance and default sports" do
    @bike.update!(default_sports: %w[bike])
    @user.activities.update_all(gear_id: nil)
    ride(@bike, 3.days.ago, 40_000)
    ride(@bike, 1.day.ago, 25_500)

    gear = list_gear

    assert_equal [ "Chaussures de trail", "Gravel", "Vélo de course" ], gear.pluck("name")
    road = gear.find { it["id"] == @bike.id }
    assert_equal "bike", road["kind"]
    assert_equal 65_500.0, road["total_distance_m"]
    assert_equal %w[bike], road["default_sports"]
    assert_equal false, road["retired"]
    assert_equal 0.0, gear.find { it["id"] == gears(:trail_shoes).id }["total_distance_m"]
  end

  test "components carry their install date, distance since install, interval and overdue flag" do
    @user.activities.update_all(gear_id: nil)
    ride(@bike, Time.utc(2026, 1, 5, 9), 4_000_000)
    ride(@bike, Time.utc(2026, 2, 5, 9), 1_200_000)
    @bike.components.create!(kind: :chain, installed_on: Date.new(2026, 1, 1), service_interval_km: 3_000)
    @bike.components.create!(kind: :custom, nickname: "Capteur", installed_on: Date.new(2026, 2, 1),
                             service_interval_km: 5_000)
    @bike.components.create!(kind: :tires, installed_on: Date.new(2025, 6, 1), service_interval_km: 1_000,
                             retired_at: Time.current, final_distance: 2_000_000)

    components = list_gear.find { it["id"] == @bike.id }["components"]

    assert_equal [
      { "kind" => "chain", "nickname" => nil, "installed_on" => "2026-01-01", "distance_since_install_m" => 5_200_000.0,
        "service_interval_m" => 3_000_000, "overdue" => true },
      { "kind" => "custom", "nickname" => "Capteur", "installed_on" => "2026-02-01",
        "distance_since_install_m" => 1_200_000.0, "service_interval_m" => 5_000_000, "overdue" => false }
    ], components
  end

  test "retired gear only when asked" do
    assert_not_includes list_gear.pluck("id"), gears(:retired_bike).id

    gear = list_gear(include_retired: true)

    assert_equal gears(:retired_bike).id, gear.last["id"], "retired gear comes after the active gear"
    assert_equal true, gear.last["retired"]
  end

  test "leaves out another rider's gear" do
    gear = list_gear(include_retired: true)

    assert_not_includes gear.pluck("id"), gears(:other_users_bike).id
    assert_not_includes response.body, "Vélo de Two"
  end

  test "declares a strict, read-only tool" do
    mcp_post mcp_modern_body("tools/list"), session: @session, headers: { "Mcp-Method" => "tools/list" }
    tool = response.parsed_body.dig("result", "tools").find { it["name"] == "list_gear" }

    assert_equal true, tool.dig("annotations", "readOnlyHint")
    item = tool.dig("outputSchema", "properties", "gear", "items")
    component = item.dig("properties", "components", "items")
    [ tool["outputSchema"], item, component ].each do |schema|
      assert_equal false, schema["additionalProperties"]
      assert_equal schema["properties"].keys.sort, schema["required"].sort
    end
  end

  private
    def list_gear(**arguments)
      mcp_call("list_gear", arguments, session: @session).dig("structuredContent", "gear")
    end

    def ride(gear, start_time, distance)
      @user.activities.create!(name: "Sortie", sport: :bike, gear:, start_time:, end_time: start_time + 1.hour,
                               location: "Paris", active_time: "PT3600S", distance:)
    end
end
