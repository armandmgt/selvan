require "test_helper"

class ActivitiesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @activity = activities(:one)
    login(users(:one))
    # Create geocodes the upload's first fix; answer from a fixture, never MapTiler.
    stub_reverse_geocode
  end

  test "should get index" do
    get activities_url
    assert_response :success
  end

  test "should get new" do
    get new_activity_url
    assert_response :success
  end

  test "new omits the global bridge navbar items on a modal route" do
    get new_activity_url, headers: { "User-Agent" => "Hotwire Native iOS" }
    assert_response :success
    assert_select "[data-bridge--navbar-buttons-target]", false
    assert_select "[data-controller~=bridge--navbar-buttons]", false
  end

  test "index keeps the global bridge navbar items on a non-modal route" do
    get activities_url, headers: { "User-Agent" => "Hotwire Native iOS" }
    assert_response :success
    assert_select "[data-controller~=bridge--navbar-buttons]"
    assert_select "a[href='#{user_path}'][data-bridge--navbar-buttons-target=item]"
  end

  test "edit omits the global bridge navbar items on a modal route" do
    get edit_activity_url(@activity), headers: { "User-Agent" => "Hotwire Native iOS" }
    assert_response :success
    assert_select "[data-bridge--navbar-buttons-target]", false
  end

  # Rendered server-side for the shells only, so a browser never ships the
  # markup and there is no flash of the wrong screen.
  test "new renders the recording review chrome for the native shells only" do
    get new_activity_url
    assert_response :success
    assert_no_match "bridge--recording-review", response.body

    get new_activity_url, headers: { "User-Agent" => "Hotwire Native iOS" }
    assert_response :success
    assert_match "bridge--recording-review", response.body
    assert_match "Temps écoulé", response.body
  end

  test "should create activity" do
    assert_difference("Activity.count") do
      post activities_url, params: { activity: { description: @activity.description, name: @activity.name, sport: @activity.sport, source_file: file_fixture_upload("fit/bike.fit") } }
    end

    assert_redirected_to activity_url(Activity.last)
  end

  test "should create activity from a GPX upload" do
    assert_difference("Activity.count") do
      post activities_url, params: { activity: { name: "GPX upload", sport: "bike", source_file: file_fixture_upload("gpx/ride.gpx") } }
    end

    assert_redirected_to activity_url(Activity.last)
    assert_operator Activity.last.distance.to_f, :>, 0
  end

  test "an upload is located from its first fix by the reverse geocoder" do
    stub_reverse_geocode(place: "Fontainebleau")

    post activities_url, params: { activity: { name: "GPX upload", sport: "bike", source_file: file_fixture_upload("gpx/ride.gpx") } }

    assert_equal "Fontainebleau", Activity.last.location
    # ride.gpx starts at lat 48.851, lon 2.353859; MapTiler takes lon,lat.
    assert_requested :get, %r{\Ahttps://api\.maptiler\.com/geocoding/2\.353859,48\.851\.json}, times: 1
  end

  test "an upload is saved as Unknown when the reverse geocoder times out or fails" do
    [ -> { stub_request(:get, ReverseGeocodeHelper::MAPTILER_GEOCODING).to_timeout },
      -> { stub_maptiler_geocoding(body: "{}", status: 503) } ].each do |outage|
      outage.call

      assert_difference("Activity.count") do
        post activities_url, params: { activity: { name: "GPX upload", sport: "bike", source_file: file_fixture_upload("gpx/ride.gpx") } }
      end
      assert_equal "Unknown", Activity.last.location
    end
  end

  # The native recorder uploads multipart/form-data (the GPX file) while asking
  # for JSON back via the Accept header — not a JSON-encoded body.
  test "JSON create returns the activity id and url with a 201 and Location header" do
    assert_difference("Activity.count") do
      post activities_url,
           params: { activity: { sport: "bike", source_file: file_fixture_upload("gpx/native_recording.gpx") } },
           headers: { "Accept" => "application/json" }
    end

    assert_response :created
    created = Activity.last
    body = response.parsed_body
    assert_equal created.id, body["id"]
    assert_equal activity_url(created), body["url"]
    assert_equal activity_url(created), response.headers["Location"]
  end

  # activity[fit_file] is an accepted alias for activity[source_file]: no client
  # in this repo sends it since ADR 0003 retired the native uploader, but builds
  # predating that change still do. See ADR 0005.
  test "accepts the legacy activity[fit_file] upload field" do
    assert_difference("Activity.count") do
      post activities_url,
           params: { activity: { sport: "bike", fit_file: file_fixture_upload("gpx/native_recording.gpx") } },
           headers: { "Accept" => "application/json" }
    end

    assert_response :created
    assert Activity.last.source_file.attached?
    assert_operator Activity.last.activity_data_points.count, :>, 0
  end

  test "source_file wins when both upload fields are sent" do
    post activities_url,
         params: { activity: { name: "Deux champs", sport: "bike",
                               source_file: file_fixture_upload("gpx/ride.gpx"),
                               fit_file: file_fixture_upload("gpx/native_recording.gpx") } },
         headers: { "Accept" => "application/json" }

    assert_response :created
    # ride.gpx has 5 points; native_recording.gpx has 10.
    assert_equal 5, Activity.last.activity_data_points.count
  end

  test "JSON create returns 422 with errors when the activity is invalid" do
    assert_no_difference("Activity.count") do
      post activities_url,
           params: { activity: { source_file: file_fixture_upload("gpx/empty.gpx") } },
           headers: { "Accept" => "application/json" }
    end

    assert_response :unprocessable_content
    assert response.parsed_body["errors"].present?
  end

  # A route-style GPX carries no <time>. Feeding those points to the data-point
  # builder used to raise NoMethodError on nil and return a 500; the extractor
  # now drops them, so this degrades to the ordinary validation failure.
  test "JSON create returns 422 for a timeless route gpx rather than raising" do
    assert_no_difference("Activity.count") do
      post activities_url,
           params: { activity: { name: "Parcours", sport: "bike", source_file: file_fixture_upload("gpx/route_no_time.gpx") } },
           headers: { "Accept" => "application/json" }
    end

    assert_response :unprocessable_content
    assert response.parsed_body["errors"].present?
  end

  test "create replaying a recording_uuid returns the activity already created" do
    uuid = SecureRandom.uuid

    assert_difference("Activity.count") do
      post activities_url, params: { activity: { name: "Sortie enregistrée", sport: "bike", recording_uuid: uuid, fit_file: file_fixture_upload("gpx/native_recording.gpx") } }
    end
    created = Activity.last
    assert_equal uuid, created.recording_uuid

    assert_no_difference("Activity.count") do
      post activities_url, params: { activity: { name: "Sortie enregistrée", sport: "bike", recording_uuid: uuid, fit_file: file_fixture_upload("gpx/native_recording.gpx") } }
    end
    assert_redirected_to activity_url(created)
  end

  test "JSON create replaying a recording_uuid answers 201 with the same activity" do
    uuid = SecureRandom.uuid
    headers = { "Accept" => "application/json" }
    params = { activity: { sport: "bike", recording_uuid: uuid, fit_file: file_fixture_upload("gpx/native_recording.gpx") } }

    post activities_url, params: params, headers: headers
    created = Activity.last

    assert_no_difference("Activity.count") do
      post activities_url, params: params, headers: headers
    end

    assert_response :created
    assert_equal created.id, response.parsed_body["id"]
  end

  test "a cookie JSON create without a CSRF token is refused" do
    params = { activity: { sport: "bike", recording_uuid: SecureRandom.uuid, fit_file: file_fixture_upload("gpx/native_recording.gpx") } }

    with_forgery_protection do
      assert_no_difference("Activity.count") do
        post activities_url, params: params, headers: { "Accept" => "application/json" }
      end
    end

    assert_response :unprocessable_content
  end

  test "a bearer JSON create needs no CSRF token" do
    reset!
    params = { activity: { sport: "bike", recording_uuid: SecureRandom.uuid, fit_file: file_fixture_upload("gpx/native_recording.gpx") } }

    with_forgery_protection do
      assert_difference("Activity.count", 1) do
        post activities_url, params: params, headers: { "Accept" => "application/json", **bearer_for(users(:one)) }
      end
    end

    assert_response :created
  end

  test "a recording_uuid belonging to another user does not resolve or collide" do
    uuid = SecureRandom.uuid
    users(:two).activities.create!(activities(:one).attributes.except("id").merge(recording_uuid: uuid))

    assert_difference("Activity.count") do
      post activities_url, params: { activity: { name: "Ma sortie", sport: "bike", recording_uuid: uuid, fit_file: file_fixture_upload("gpx/native_recording.gpx") } }
    end
    assert_equal users(:one), Activity.last.user
  end

  test "create accepts a visibility from the form" do
    post activities_url, params: { activity: { name: "Publique", sport: "bike", visibility: "public", fit_file: file_fixture_upload("gpx/ride.gpx") } }
    assert_equal "public", Activity.last.visibility
  end

  test "should show activity" do
    get activity_url(@activity)
    assert_response :success
  end

  test "renders the heart rate zones partial when the user has a max HR and the activity has HR samples" do
    users(:one).update!(max_heart_rate: 200)
    t = Time.zone.parse("2026-01-01 10:00:00")
    [ 110, 130, 150, 170, 190 ].each_with_index do |hr, i|
      @activity.activity_data_points.create!(recorded_at: t + i.seconds, heart_rate: hr)
    end

    get activity_url(@activity)

    assert_response :success
    assert_select "h3", text: I18n.t("activity.heart_rate_zone.title")
    assert_select "th", text: I18n.t("activity.heart_rate_zone.zone")
    assert_select "td", text: I18n.t("activity.heart_rate_zone.z1")
  end

  test "shows the effort score with a band relative to recent scores" do
    @activity.update_columns(effort_score: 130, effort_score_source: "heart_rate")
    [ 1, 2, 3 ].each do |n|
      start = @activity.start_time - n.weeks
      users(:one).activities.create!(name: "x", sport: :bike, start_time: start, end_time: start + 1.hour,
                                     location: "Paris", active_time: "PT3600S", effort_score: 100, effort_score_source: :heart_rate)
    end

    get activity_url(@activity)

    assert_select "##{ActionView::RecordIdentifier.dom_id(@activity, :effort_score)}" do
      assert_select "h3", text: /Score d'effort/
      assert_select "span", text: "130"
      assert_select ".badge", text: "Plus dur que d'habitude"
    end
  end

  test "shows no effort score for an unscored activity" do
    get activity_url(@activity)

    assert_select "##{ActionView::RecordIdentifier.dom_id(@activity, :effort_score)}", count: 0
  end

  test "should get edit" do
    get edit_activity_url(@activity)
    assert_response :success
  end

  test "edit offers to hide the map" do
    get edit_activity_url(@activity)

    assert_select "input[type=checkbox][name='activity[map_hidden]']"
  end

  test "hides an activity's map" do
    patch activity_url(@activity), params: { activity: { map_hidden: "1" } }

    assert_redirected_to activity_url(@activity)
    assert_predicate @activity.reload, :map_hidden?
  end

  test "should update activity" do
    patch activity_url(@activity), params: { activity: { description: @activity.description, name: @activity.name, sport: @activity.sport } }
    assert_redirected_to activity_url(@activity)
  end

  test "updating the name clears the name_pending flag" do
    activity = activities(:awaiting_name)
    patch activity_url(activity), params: { activity: { name: "Sortie nommée" } }
    assert_redirected_to activity_url(activity)
    refute activity.reload.name_pending
    assert_equal "Sortie nommée", activity.name
  end

  test "inline rename responds with turbo_stream replacing the prompt containers" do
    activity = activities(:awaiting_name)
    patch activity_url(activity),
          params: { from: "name_prompt", activity: { name: "Sortie nommée" } },
          as: :turbo_stream

    assert_response :success
    assert_match "turbo-stream", @response.body
    assert_match "navbar_name_prompts", @response.body
    assert_match "dashboard_name_prompts", @response.body
    assert_select "turbo-stream[action=replace][target=?]", ActionView::RecordIdentifier.dom_id(activity)
    refute activity.reload.name_pending
  end

  # The model's refresh broadcast carries the form's request_id, which Turbo
  # ignores on the page that sent it, so the stream itself has to update the card.
  test "inline rename replaces the activity card with the new name" do
    activity = activities(:awaiting_name)
    patch activity_url(activity),
          params: { from: "name_prompt", activity: { name: "Sortie nommée" } },
          as: :turbo_stream

    assert_select "turbo-stream[action=replace][target=?]", "activity_#{activity.id}" do
      assert_select "template", text: /Sortie nommée/
    end
  end

  test "update from edit page redirects to show" do
    activity = activities(:one)
    patch activity_url(activity),
          params: { activity: { name: "Renommée depuis l'edit" } },
          as: :turbo_stream

    assert_redirected_to activity_url(activity)
    assert_equal "Renommée depuis l'edit", activity.reload.name
  end

  test "a visibility-only update changes only visibility and does not clear name_pending" do
    activity = activities(:awaiting_name)
    original_name = activity.name
    patch activity_url(activity), params: { activity: { visibility: "shareable" } }

    assert_redirected_to activity_url(activity)
    assert_nil flash[:notice]
    activity.reload
    assert_equal "shareable", activity.visibility
    assert activity.name_pending, "name_pending should remain set"
    assert_equal original_name, activity.name
  end

  test "a visibility-only Turbo Stream update replaces just the share section" do
    activity = activities(:awaiting_name)
    patch activity_url(activity), params: { activity: { visibility: "public" } }, as: :turbo_stream

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action=replace][target=?]", "share_section_activity_#{activity.id}"
    assert_select "turbo-stream", count: 1
    activity.reload
    assert_equal "public", activity.visibility
    assert activity.name_pending, "name_pending should remain set"
  end

  test "the share section's visibility control submits to update" do
    activity = activities(:one)
    get activity_url(activity)

    assert_select "##{"share_section_activity_#{activity.id}"} form[action=?]", activity_path(activity)
  end

  # --- Gear ------------------------------------------------------------------

  test "an upload with no gear field gets its sport's default gear" do
    gears(:road_bike).update!(default_sports: %w[bike])

    post activities_url, params: { activity: { name: "Défaut", sport: "bike", source_file: file_fixture_upload("gpx/ride.gpx") } }

    assert_equal gears(:road_bike), Activity.last.gear
  end

  test "a native recording gets its sport's default gear" do
    gears(:road_bike).update!(default_sports: %w[bike])

    post activities_url,
         params: { activity: { sport: "bike", recording_uuid: SecureRandom.uuid,
                               source_file: file_fixture_upload("gpx/native_recording.gpx") } },
         headers: { "User-Agent" => "Hotwire Native iOS" }

    assert_equal gears(:road_bike), Activity.last.gear
  end

  test "choosing no gear in the picker keeps the activity without gear" do
    gears(:road_bike).update!(default_sports: %w[bike])

    post activities_url, params: { activity: { name: "Sans", sport: "bike", gear_id: "", source_file: file_fixture_upload("gpx/ride.gpx") } }

    assert_nil Activity.last.gear
  end

  test "the chosen gear wins over the default" do
    gears(:road_bike).update!(default_sports: %w[bike])

    post activities_url, params: { activity: { name: "Choisi", sport: "bike", gear_id: gears(:gravel_bike).id,
                                               source_file: file_fixture_upload("gpx/ride.gpx") } }

    assert_equal gears(:gravel_bike), Activity.last.gear
  end

  test "another user's gear is refused" do
    assert_no_difference("Activity.count") do
      post activities_url, params: { activity: { name: "Volé", sport: "bike", gear_id: gears(:other_users_bike).id,
                                                 source_file: file_fixture_upload("gpx/ride.gpx") } }
    end

    assert_response :unprocessable_content
  end

  test "the picker offers only active gear of the sport's kind" do
    get edit_activity_url(@activity)

    assert_select "select#activity_gear_id option", text: "Vélo de course"
    assert_select "select#activity_gear_id option", text: "Gravel"
    assert_select "select#activity_gear_id option", text: "Chaussures de trail", count: 0
    assert_select "select#activity_gear_id option", text: /Vieux biclou/, count: 0
    assert_select "select#activity_gear_id option", text: /Vélo de Two/, count: 0
  end

  test "the picker keeps an activity's retired gear so saving doesn't unassign it" do
    @activity.update!(gear: gears(:retired_bike))

    get edit_activity_url(@activity)

    assert_select "select#activity_gear_id option[selected]", text: "Vieux biclou (retiré)"
  end

  test "the picker is withheld for a sport without gear" do
    @activity.update!(sport: "swim")

    get edit_activity_url(@activity)

    assert_select "#activity_gear_field[hidden] select[disabled]"
  end

  test "updating assigns the chosen gear" do
    patch activity_url(@activity), params: { activity: { gear_id: gears(:gravel_bike).id } }

    assert_equal gears(:gravel_bike), @activity.reload.gear
  end

  test "the activity page shows the gear used and links to it" do
    @activity.update!(gear: gears(:road_bike))

    get activity_url(@activity)

    assert_select "#gear_activity_#{@activity.id} a[href='#{gear_path(gears(:road_bike))}']", text: "Vélo de course"
  end

  test "the bell counts components past their interval and links to the bike" do
    bike = gears(:road_bike)
    activities(:this_week_ride).update!(gear: bike)
    component = bike.components.create!(kind: "chain", installed_on: 1.year.ago.to_date, service_interval_km: 10)
    pending = users(:one).activities.awaiting_name.count

    get activities_url

    assert_select "#navbar_name_prompts[data-bridge--notification-count-count-value=?]", (pending + 1).to_s
    assert_select "#bell_gear_component_#{component.id} a[href='#{gear_path(bike)}']", text: /Chaîne/
  end

  test "should destroy activity" do
    assert_difference("Activity.count", -1) do
      delete activity_url(@activity)
    end

    assert_redirected_to activities_url
  end
  test "a ride with power shows weighted power and, with an FTP, power zones and a TSS score" do
    users(:one).update_columns(ftp: 250)
    @activity.update_columns(normalized_power: 212.4, effort_score: 64, effort_score_source: "power")
    t = Time.zone.parse("2026-01-01 10:00:00")
    [ 100, 200, 300, 400 ].each_with_index { |watts, i| @activity.activity_data_points.create!(recorded_at: t + i, power: watts) }

    get activity_url(@activity)

    assert_select ".stat-title, div, span", text: "Puissance pondérée"
    assert_match "212 W", response.body
    assert_select "#power_zones" do
      assert_select "h3", text: "Zones de puissance"
      assert_select "td", text: "Z7 · Neuromusculaire"
      assert_select "td", text: "≥ 375"
    end
    assert_select "##{ActionView::RecordIdentifier.dom_id(@activity, :effort_score)} h3[title*=TSS]"
  end

  test "a ride with power but no FTP invites to set one; a ride without power shows no power section" do
    @activity.update_columns(normalized_power: 200)
    @activity.activity_data_points.create!(recorded_at: Time.zone.parse("2026-01-01 10:00"), power: 200)

    get activity_url(@activity)
    assert_select "#power_zones", count: 0
    assert_match "Définissez votre FTP", response.body

    @activity.update_columns(normalized_power: nil)
    get activity_url(@activity)
    assert_no_match "Puissance pondérée", response.body
    assert_no_match "Définissez votre FTP", response.body
  end

  private
    def with_forgery_protection
      original = ActionController::Base.allow_forgery_protection
      ActionController::Base.allow_forgery_protection = true
      yield
    ensure
      ActionController::Base.allow_forgery_protection = original
    end
end
