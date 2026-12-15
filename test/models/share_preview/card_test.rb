require "test_helper"

class SharePreview::CardTest < ActiveSupport::TestCase
  setup do
    @activity = activities(:shareable)
    @route = planned_routes(:shareable)
  end

  def card(record = @activity) = SharePreview::Card.new(record)

  test "an activity's description is sport, distance, D+ and moving duration in French" do
    @activity.update!(sport: :gravel_ride, distance: 82_430, total_elevation_gain: 1240.4, active_time: "PT3H12M30S")

    assert_equal "Gravel · 82,4 km · 1 240 m D+ · 3 h 12", card.description
  end

  test "a duration under an hour is in minutes" do
    @activity.update!(active_time: "PT45M10S", total_elevation_gain: nil)

    assert_equal "Vélo de route · 20,0 km · 45 min", card.description
  end

  test "never describes heart rate, power or cadence" do
    create_track(@activity)
    @activity.activity_data_points.update_all(heart_rate: 151, power: 211, cadence: 87)
    @activity.update!(normalized_power: 228)
    assert_equal 151, @activity.avg_heart_rate

    [ "151", "211", "228", "87", "bpm", "W" ].each do |personal|
      assert_no_match(/\b#{personal}\b/, card.description)
      assert(card.metrics.none? { |_label, value| value.include?(personal) })
    end
  end

  test "a planned route's description is distance and D+" do
    assert_equal "8,0 km · 40 m D+", card(@route).description
  end

  test "the title falls back to the share page's default" do
    @activity.name = ""

    assert_equal "Activité", card.title
  end

  test "an activity with a visible trace gets the map card, drawn from the trimmed geometry" do
    create_track(@activity)

    assert_equal :map, card.kind
    drawn = card.lines.flatten(1).map(&:last).to_set
    assert_not_includes drawn, track_lat(0)
    assert_not_includes drawn, track_lat(60)
    assert_includes drawn, track_lat(30)
  end

  test "an address zone splits the drawn trace and its points are never drawn" do
    create_track(@activity)
    @activity.user.update!(map_hide_start_end_distance: 0)
    @activity.user.map_privacy_zones.create!(latitude: track_lat(30), longitude: MapTrackHelper::LNG, radius: 200)

    lines = card.lines
    assert_equal 2, lines.size
    drawn = lines.flatten(1).map(&:last).to_set
    (26..34).each { assert_not_includes drawn, track_lat(it) }
  end

  test "a hidden map gets the stats card" do
    create_track(@activity)
    @activity.update!(map_hidden: true)

    assert_equal :stats, card.kind
    assert_empty card.lines
  end

  test "a fully trimmed trace gets the stats card" do
    create_track(@activity, points: 30)
    @activity.user.update!(map_hide_start_end_distance: 1000)

    assert_equal :stats, card.kind
  end

  test "a planned route without a path gets the stats card; with one, the map card" do
    assert_equal :stats, card(@route).kind

    @route.update_columns(path: "SRID=4326;LINESTRING(2.35 48.85, 2.36 48.86)")
    assert_equal :map, card(@route.reload).kind
  end

  test "the digest follows the trim, address zones, map hiding and name" do
    create_track(@activity)
    owner = @activity.user
    digests = [ card.digest ]

    assert_equal digests.last, card.digest

    owner.update!(map_hide_start_end_distance: 1000)
    digests << card.digest
    owner.map_privacy_zones.create!(latitude: track_lat(30), longitude: MapTrackHelper::LNG, radius: 200)
    digests << card.digest
    @activity.update!(name: "Nouveau nom")
    digests << card.digest
    @activity.update!(map_hidden: true)
    digests << card.digest

    assert_equal digests.size, digests.uniq.size
  end

  test "renders a 1200×630 PNG for both cards" do
    stats = Vips::Image.new_from_buffer(card.render, "")
    create_track(@activity)
    map = Vips::Image.new_from_buffer(card.render, "")

    [ stats, map ].each do |image|
      assert_equal [ 1200, 630 ], [ image.width, image.height ]
      assert_equal "pngload_buffer", image.get("vips-loader")
    end
  end
end
