require "application_system_test_case"

class PlannedRoutesTest < ApplicationSystemTestCase
  test "the route planner's map initialises" do
    login(users(:one))
    visit new_planned_route_url

    assert_selector "canvas.maplibregl-canvas", wait: 15
  end

  test "changing a planned route's visibility updates the share section without a reload" do
    login(users(:one))
    planned_route = planned_routes(:one)
    visit planned_route_url(planned_route)
    page.execute_script("window.__notReloaded = true")
    assert_no_text "Partager — copier le lien"

    find("label", text: "Lien partageable").click

    assert_text "Partager — copier le lien"
    assert page.evaluate_script("window.__notReloaded"), "the page should not have reloaded"
    assert_equal "shareable", planned_route.reload.visibility
  end

  test "saving an edited route as a new route leaves the original alone" do
    fake_client = Object.new
    fake_client.define_singleton_method(:route) do |waypoints:, profile:|
      BRouterClient::Route.new(coordinates: waypoints.dup, elevations: [ 10.0, 20.0 ],
                               distance_meters: 1234, elevation_gain_meters: 42)
    end
    BRouterClient.define_singleton_method(:new) { fake_client }
    login(users(:one))
    original = planned_routes(:one)
    visit edit_planned_route_url(original)

    fill_in "Nom", with: "Variante par le bois"
    # Without a MapTiler key the map never loads, so the planner never seeds its
    # waypoints and leaves its save buttons disabled.
    page.execute_script(<<~JS, original.waypoints.to_json)
      document.querySelector("[data-route-planner-target=waypointsField]").value = arguments[0]
      document.querySelector("[data-route-planner-target=saveAsNew]").disabled = false
    JS
    click_on "Enregistrer comme nouvel itinéraire"

    assert_text "Itinéraire enregistré comme nouvel itinéraire."
    assert_text "Variante par le bois"
    assert_equal "Boucle Vincennes", original.reload.name
    assert users(:one).planned_routes.exists?(name: "Variante par le bois")
  ensure
    BRouterClient.singleton_class.remove_method(:new) if BRouterClient.singleton_class.instance_methods(false).include?(:new)
  end

  [ [ "desktop", 1400, 900 ], [ "mobile", 390, 844 ] ].each do |label, width, height|
    test "adding and removing a tag on the detail page (#{label})" do
      page.driver.browser.manage.window.resize_to(width, height)
      login(users(:one))
      planned_route = planned_routes(:one)
      visit planned_route_url(planned_route)
      page.execute_script("window.__notReloaded = true")

      fill_in "planned_route[tags][]", with: "Boucle,"

      within "##{ActionView::RecordIdentifier.dom_id(planned_route, :tags_section)}" do
        assert_selector "li", text: "Boucle"
      end
      assert_equal %w[Boucle], planned_route.reload.tags

      find("input[type=text][name='planned_route[tags][]']").set("gravel")
      find("input[type=text][name='planned_route[tags][]']").send_keys(:enter)
      assert_selector "li", text: "gravel"
      assert_equal %w[Boucle gravel], planned_route.reload.tags

      find("button[aria-label='Retirer l’étiquette Boucle']").click
      assert_no_selector "li", text: "Boucle"
      assert_equal %w[gravel], planned_route.reload.tags
      assert page.evaluate_script("window.__notReloaded"), "the page should not have reloaded"
    end

    test "filtering the list by tag (#{label})" do
      page.driver.browser.manage.window.resize_to(width, height)
      login(users(:one))
      tagged = planned_routes(:one)
      tagged.update!(tags: %w[boucle])
      other = users(:one).planned_routes.create!(name: "Sortie sans étiquette", sport: "bike", waypoints: tagged.waypoints, tags: %w[autre])
      visit planned_routes_url

      assert_text other.name
      within("#tag_filter") { click_on "boucle" }

      assert_text tagged.name
      assert_no_text other.name
      assert_current_path(/tags/)

      within("#tag_filter") { click_on "autre" }
      assert_text "Aucun parcours"
      click_on "Effacer le filtre"
      assert_text other.name
    end
  end
end
