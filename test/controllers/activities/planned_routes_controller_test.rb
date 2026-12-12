require "test_helper"

class Activities::PlannedRoutesControllerTest < ActionDispatch::IntegrationTest
  TRACK = (0...200).map { |i| [ 2.35 + (i * 0.001), 48.85 + (Math.sin(i / 7.0) * 0.002) ] }.freeze

  setup do
    @activity = activities(:one)
    @activity.update_columns(path: line_string(TRACK))
    login(users(:one))
  end

  teardown do
    restore_brouter_client_new
  end

  test "creates a private planned route seeded from the activity's path" do
    routed_waypoints = nil
    stub_brouter_success { |waypoints| routed_waypoints = waypoints }

    assert_difference -> { users(:one).planned_routes.count }, 1 do
      post activity_planned_route_path(@activity)
    end

    route = users(:one).planned_routes.order(:created_at).last
    assert_redirected_to planned_route_path(route)
    assert_equal "Itinéraire créé à partir de l'activité.", flash[:notice]
    assert_equal "Sortie VTT (copie)", route.name
    assert_equal "bike", route.sport
    assert route.visibility_private?
    assert_empty route.tags
    assert_operator route.waypoints.length, :>=, 2
    assert_operator route.waypoints.length, :<=, PlannedRoute::MAX_SEEDED_WAYPOINTS
    assert_equal TRACK.first, route.waypoints.first
    assert_equal TRACK.last, route.waypoints.last
    assert_equal route.waypoints, routed_waypoints
    assert_not_nil route.path
    assert_equal 1234, route.distance_meters
  end

  test "someone else's activity is not found and creates nothing" do
    other = activities(:two)
    other.update_columns(path: line_string(TRACK))
    stub_brouter_success

    assert_no_difference -> { PlannedRoute.count } do
      post activity_planned_route_path(other)
    end
    assert_response :not_found
  end

  test "an activity with an unroutable sport creates nothing" do
    @activity.update_columns(sport: "swim")
    stub_brouter_success

    assert_no_difference -> { PlannedRoute.count } do
      post activity_planned_route_path(@activity)
    end
    assert_redirected_to activity_path(@activity)
    assert_equal "Cette activité ne peut pas servir de base à un itinéraire.", flash[:alert]
  end

  test "an activity without a path creates nothing" do
    @activity.update_columns(path: nil)
    stub_brouter_success

    assert_no_difference -> { PlannedRoute.count } do
      post activity_planned_route_path(@activity)
    end
    assert_redirected_to activity_path(@activity)
  end

  test "a BRouter failure returns to the activity with an error and creates nothing" do
    stub_brouter_failure(BRouterClient::Error, "boom")

    assert_no_difference -> { PlannedRoute.count } do
      post activity_planned_route_path(@activity)
    end
    assert_redirected_to activity_path(@activity)
    assert_equal I18n.t("planned_route.errors.routing_failed"), flash[:alert]
  end

  test "no route found returns to the activity with an error and creates nothing" do
    stub_brouter_failure(BRouterClient::NoRouteFound, "no track found")

    assert_no_difference -> { PlannedRoute.count } do
      post activity_planned_route_path(@activity)
    end
    assert_redirected_to activity_path(@activity)
    assert_equal I18n.t("planned_route.errors.no_route"), flash[:alert]
  end

  test "the activity page offers the action on an owned bike activity with a path" do
    get activity_path(@activity)

    assert_select "form[action=?] button", activity_planned_route_path(@activity), text: "Copier en tant qu'itinéraire"
  end

  test "the activity page hides the action for a swim" do
    @activity.update_columns(sport: "swim")

    get activity_path(@activity)

    assert_select "form[action=?]", activity_planned_route_path(@activity), false
  end

  test "the activity page hides the action without a path" do
    @activity.update_columns(path: nil)

    get activity_path(@activity)

    assert_select "form[action=?]", activity_planned_route_path(@activity), false
  end

  test "the shared activity page never offers the action, even to its owner" do
    shareable = activities(:shareable)
    shareable.update_columns(path: line_string(TRACK))
    login(users(:two))

    get shared_activity_path(shareable.signed_id(purpose: :share))

    assert_response :success
    assert_select "form[action=?]", activity_planned_route_path(shareable), false
  end

  private

  def line_string(points)
    "SRID=4326;LINESTRING(#{points.map { |lon, lat| "#{lon} #{lat}" }.join(', ')})"
  end

  def stub_brouter_success(&on_route)
    fake_client = Object.new
    fake_client.define_singleton_method(:route) do |waypoints:, profile:|
      on_route&.call(waypoints)
      BRouterClient::Route.new(coordinates: waypoints.dup, elevations: waypoints.map { 10.0 },
                               distance_meters: 1234, elevation_gain_meters: 42)
    end
    BRouterClient.define_singleton_method(:new) { fake_client }
  end

  def stub_brouter_failure(error, message)
    fake_client = Object.new
    fake_client.define_singleton_method(:route) { |**_| raise error, message }
    BRouterClient.define_singleton_method(:new) { fake_client }
  end

  def restore_brouter_client_new
    return unless BRouterClient.singleton_class.instance_methods(false).include?(:new)

    BRouterClient.singleton_class.remove_method(:new)
  end
end
