require "test_helper"

class ConfigurationsControllerTest < ActionDispatch::IntegrationTest
  # No login/setup: native apps fetch path configuration before authenticating,
  # so these endpoints must be reachable without a session.

  test "ios_v1 returns path configuration without authentication" do
    get ios_configuration_path

    assert_response :success
    assert_equal "application/json", response.media_type
    body = response.parsed_body
    assert_kind_of Array, body["rules"]
    assert body["rules"].any? { |rule| rule["patterns"].include?("/.*") }
    assert_cross_tab_rules body["rules"]
    assert_heatmap_disables_pull_to_refresh body["rules"]
    assert_map_settings body["settings"]
  end

  test "both platforms mark the pages a signed-out user can visit as unauthenticated" do
    signed_out_paths = %w[
      /session/new /users/new /passwords/new /passwords/abc123/edit /email_verification
      /privacy /support /a/abc123 /r/abc123
    ]
    signed_in_paths = %w[/ /activities /activities/42 /planned_routes /planned_routes/new]

    { ios_configuration_path => "ios_v1", android_configuration_path => "android_v1",
      ios_v2_configuration_path => "ios_v2", android_v2_configuration_path => "android_v2",
      ios_v3_configuration_path => "ios_v3", android_v3_configuration_path => "android_v3",
      ios_v4_configuration_path => "ios_v4", android_v4_configuration_path => "android_v4",
      ios_v5_configuration_path => "ios_v5", android_v5_configuration_path => "android_v5" }.each do |path, platform|
      get path
      rules = response.parsed_body["rules"]

      signed_out_paths.each do |location|
        assert unauthenticated?(rules, location), "#{platform}: #{location} must be marked unauthenticated"
      end
      signed_in_paths.each do |location|
        assert_not unauthenticated?(rules, location), "#{platform}: #{location} must not be marked unauthenticated"
      end
    end
  end

  test "android_v1 returns path configuration without authentication" do
    get android_configuration_path

    assert_response :success
    assert_equal "application/json", response.media_type
    rules = response.parsed_body["rules"]
    assert_kind_of Array, rules
    # Android rules must route to a registered fragment destination via `uri`.
    catch_all = rules.find { |rule| rule["patterns"].include?(".*") }
    assert_equal "hotwire://fragment/web", catch_all.dig("properties", "uri")
    assert_cross_tab_rules rules
    assert_heatmap_disables_pull_to_refresh rules
    assert_map_settings response.parsed_body["settings"]
  end

  test "v2 keeps every v1 rule for both platforms" do
    { ios_configuration_path => ios_v2_configuration_path,
      android_configuration_path => android_v2_configuration_path }.each do |v1, v2|
      get v1
      v1_body = response.parsed_body
      get v2

      assert_response :success
      assert_equal v1_body["settings"], response.parsed_body["settings"]
      assert_equal v1_body["rules"], response.parsed_body["rules"].first(v1_body["rules"].size)
    end
  end

  test "v2 routes the Activités list to its native screen; v1 keeps the web page" do
    get ios_v2_configuration_path
    assert_equal "activities_list", properties_for(response.parsed_body["rules"], "/activities")["view_controller"]
    get android_v2_configuration_path
    assert_equal "hotwire://fragment/activities_list", properties_for(response.parsed_body["rules"], "/activities")["uri"]

    get ios_configuration_path
    assert_nil properties_for(response.parsed_body["rules"], "/activities")["view_controller"]
    get android_configuration_path
    assert_equal "hotwire://fragment/web", properties_for(response.parsed_body["rules"], "/activities")["uri"]
  end

  test "v2 leaves the Activités list's neighbours on the web" do
    %w[/activities/42 /activities/new /activities/42/edit /activities/import].each do |location|
      get ios_v2_configuration_path
      assert_nil properties_for(response.parsed_body["rules"], location)["view_controller"], location
      get android_v2_configuration_path
      assert_equal "hotwire://fragment/web", properties_for(response.parsed_body["rules"], location)["uri"], location
    end
  end

  test "v3 keeps every v2 rule for both platforms" do
    { ios_v2_configuration_path => ios_v3_configuration_path,
      android_v2_configuration_path => android_v3_configuration_path }.each do |v2, v3|
      get v2
      v2_body = response.parsed_body
      get v3

      assert_response :success
      assert_equal v2_body["settings"], response.parsed_body["settings"]
      assert_equal v2_body["rules"], response.parsed_body["rules"].first(v2_body["rules"].size)
    end
  end

  test "v3 routes the activity detail to its native screen; v2 keeps the web page" do
    %w[/activities/42 /activities/7].each do |location|
      get ios_v3_configuration_path
      assert_equal "activity_detail", properties_for(response.parsed_body["rules"], location)["view_controller"], location
      get android_v3_configuration_path
      assert_equal "activity_detail", properties_for(response.parsed_body["rules"], location)["native_screen"], location

      get ios_v2_configuration_path
      assert_nil properties_for(response.parsed_body["rules"], location)["view_controller"], location
      get android_v2_configuration_path
      assert_nil properties_for(response.parsed_body["rules"], location)["native_screen"], location
    end
  end

  test "v3 keeps the Activités list native and the detail's neighbours on the web" do
    get ios_v3_configuration_path
    assert_equal "activities_list", properties_for(response.parsed_body["rules"], "/activities")["view_controller"]
    get android_v3_configuration_path
    assert_equal "hotwire://fragment/activities_list", properties_for(response.parsed_body["rules"], "/activities")["uri"]

    %w[/activities/new /activities/42/edit /activities/42.gpx /activities/import /activities/42/streams].each do |location|
      get ios_v3_configuration_path
      assert_nil properties_for(response.parsed_body["rules"], location)["view_controller"], location
      get android_v3_configuration_path
      properties = properties_for(response.parsed_body["rules"], location)
      assert_nil properties["native_screen"], location
      assert_equal "hotwire://fragment/web", properties["uri"], location
    end
  end

  test "the detail's edit form stays a Hotwire modal in v3" do
    { ios_v3_configuration_path => "ios_v3", android_v3_configuration_path => "android_v3" }.each do |path, platform|
      get path
      assert_equal "modal", properties_for(response.parsed_body["rules"], "/activities/42/edit")["context"], platform
    end
  end

  test "v4 keeps every v3 rule for both platforms" do
    { ios_v3_configuration_path => ios_v4_configuration_path,
      android_v3_configuration_path => android_v4_configuration_path }.each do |v3, v4|
      get v3
      v3_body = response.parsed_body
      get v4

      assert_response :success
      assert_equal v3_body["settings"], response.parsed_body["settings"]
      assert_equal v3_body["rules"], response.parsed_body["rules"].first(v3_body["rules"].size)
    end
  end

  test "v4 routes the route planner to its native screen as a modal; v3 keeps the web page" do
    %w[/planned_routes/new /planned_routes/new?sport=run /planned_routes/42/edit].each do |location|
      get ios_v4_configuration_path
      properties = properties_for(response.parsed_body["rules"], location)
      assert_equal "planner", properties["view_controller"], location
      assert_equal "modal", properties["context"], location
      get android_v4_configuration_path
      properties = properties_for(response.parsed_body["rules"], location)
      assert_equal "planner", properties["native_screen"], location
      assert_equal "modal", properties["context"], location

      get ios_v3_configuration_path
      assert_nil properties_for(response.parsed_body["rules"], location)["view_controller"], location
      get android_v3_configuration_path
      assert_nil properties_for(response.parsed_body["rules"], location)["native_screen"], location
    end
  end

  test "v4 leaves the planner's neighbours on the web" do
    %w[/planned_routes /planned_routes/42 /planned_routes/42.gpx /planned_routes/42/edit.json /planned_routes/new/extra].each do |location|
      get ios_v4_configuration_path
      assert_nil properties_for(response.parsed_body["rules"], location)["view_controller"], location
      get android_v4_configuration_path
      properties = properties_for(response.parsed_body["rules"], location)
      assert_nil properties["native_screen"], location
      assert_equal "hotwire://fragment/web", properties["uri"], location
    end
  end

  test "v5 keeps every v4 rule for both platforms" do
    { ios_v4_configuration_path => ios_v5_configuration_path,
      android_v4_configuration_path => android_v5_configuration_path }.each do |v4, v5|
      get v4
      v4_body = response.parsed_body
      get v5

      assert_response :success
      assert_equal v4_body["settings"], response.parsed_body["settings"]
      assert_equal v4_body["rules"], response.parsed_body["rules"].first(v4_body["rules"].size)
    end
  end

  test "v5 routes the Tableau de bord to its native screen in its own tab; v4 keeps the web page" do
    get ios_v5_configuration_path
    properties = properties_for(response.parsed_body["rules"], "/")
    assert_equal "dashboard", properties["view_controller"]
    assert_equal "dashboard", properties["tab"]
    get android_v5_configuration_path
    properties = properties_for(response.parsed_body["rules"], "/")
    assert_equal "hotwire://fragment/native_dashboard", properties["uri"]
    assert_equal "dashboard", properties["tab"]

    get ios_v4_configuration_path
    assert_nil properties_for(response.parsed_body["rules"], "/")["view_controller"]
    get android_v4_configuration_path
    assert_equal "hotwire://fragment/web", properties_for(response.parsed_body["rules"], "/")["uri"]
  end

  test "v5 leaves the pages the Tableau de bord links to on the web" do
    %w[/records /gears/42 /planned_routes /heatmap].each do |location|
      get ios_v5_configuration_path
      assert_nil properties_for(response.parsed_body["rules"], location)["view_controller"], location
      get android_v5_configuration_path
      assert_equal "hotwire://fragment/web", properties_for(response.parsed_body["rules"], location)["uri"], location
    end
  end

  private
    # Properties accumulate top-down: later matching rules override earlier ones.
    def properties_for(rules, location)
      rules.select { |rule| rule["patterns"].any? { |pattern| Regexp.new(pattern).match?(location) } }
        .reduce({}) { |properties, rule| properties.merge(rule["properties"]) }
    end

    # Properties accumulate top-down, so the last matching rule that sets the key wins.
    def unauthenticated?(rules, location)
      rules.select { |rule| rule["patterns"].any? { |pattern| Regexp.new(pattern).match?(location) } }
        .filter_map { |rule| rule["properties"]["unauthenticated"] }
        .last == true
    end

    # The heatmap is a full-screen map: dragging down must pan it, not reload it.
    def assert_heatmap_disables_pull_to_refresh(rules)
      heatmap = rules.rindex do |rule|
        rule["patterns"].any? { |pattern| Regexp.new(pattern).match?("/heatmap") } &&
          rule["properties"].key?("pull_to_refresh_enabled")
      end
      assert_equal false, rules[heatmap].dig("properties", "pull_to_refresh_enabled")
      assert rules[heatmap]["patterns"].any? { |pattern| Regexp.new(pattern).match?("/heatmap?sport=running") }
      assert rules[heatmap]["patterns"].none? { |pattern| Regexp.new(pattern).match?("/heatmap/tiles/1/0/0") }
    end

    # The native recording screen's MapLibre map reads its style URL + accent from
    # `settings.map` at launch (there's no webview to bridge it over).
    def assert_map_settings(settings)
      assert_includes settings["map_style_url"], "api.maptiler.com", "map_style_url must be the MapTiler style"
      assert_match(/\A#[0-9a-fA-F]{6}\z/, settings["map_accent"], "map_accent must be a hex colour")
    end

    # Cross-tab routing rules tag each section with the tab that owns it, and must
    # sit after the catch-all (so `tab` merges onto it) but before the modal rule
    # (so modals still present over the current tab). Both platforms share them.
    def assert_cross_tab_rules(rules)
      tab_names = rules.filter_map { |rule| rule.dig("properties", "tab") }
      assert_equal %w[dashboard activities planned_routes], tab_names

      activities = rules.index { |rule| rule.dig("properties", "tab") == "activities" }
      catch_all = rules.index { |rule| rule["patterns"].include?("/.*") || rule["patterns"].include?(".*") }
      modal = rules.index { |rule| rule["patterns"].include?("/new$") }
      assert catch_all < activities, "tab rules must follow the catch-all"
      assert activities < modal, "tab rules must precede the modal rule"
    end
end
