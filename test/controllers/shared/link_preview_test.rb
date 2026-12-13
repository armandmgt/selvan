require "test_helper"

class Shared::LinkPreviewTest < ActionDispatch::IntegrationTest
  setup do
    @activity = activities(:shareable)
    @route = planned_routes(:shareable)
  end

  def token_for(record, purpose: :share) = record.signed_id(purpose:)

  def meta(property)
    css_select("meta[property='#{property}'], meta[name='#{property}']").first&.[]("content")
  end

  def assert_link_preview(title:, image_path:)
    assert_response :success
    assert_equal title, meta("og:title")
    assert_predicate meta("og:description"), :present?
    assert_match %r{\Ahttp://www\.example\.com#{Regexp.escape(image_path)}\?v=\h{16}\z}, meta("og:image")
    assert_equal "1200", meta("og:image:width")
    assert_equal "630", meta("og:image:height")
    assert_equal "summary_large_image", meta("twitter:card")
  end

  %w[shareable public].each do |visibility|
    test "a #{visibility} activity's share page carries link-preview metadata" do
      @activity.update!(visibility:)
      token = token_for(@activity)

      get shared_activity_url(token)

      assert_link_preview title: @activity.name, image_path: "/a/#{token}/preview.png"
      assert_equal SharePreview::Card.new(@activity).description, meta("og:description")
    end

    test "a #{visibility} planned route's share page carries link-preview metadata" do
      @route.update!(visibility:)
      token = token_for(@route)

      get shared_planned_route_url(token)

      assert_link_preview title: @route.name, image_path: "/r/#{token}/preview.png"
      assert_equal "8,0 km · 40 m D+", meta("og:description")
    end
  end

  test "the activity description leaves out heart rate and power" do
    create_track(@activity)
    @activity.activity_data_points.update_all(heart_rate: 151, power: 211)

    get shared_activity_url(token_for(@activity))

    assert_no_match(/151|211|bpm/, meta("og:description"))
  end

  test "the preview is a 1200×630 PNG served without authentication" do
    create_track(@activity)

    [ shared_activity_preview_url(token_for(@activity)), shared_planned_route_preview_url(token_for(@route)) ].each do |url|
      get url

      assert_response :success
      assert_equal "image/png", response.media_type
      image = Vips::Image.new_from_buffer(response.body, "")
      assert_equal [ 1200, 630 ], [ image.width, image.height ]
    end
  end

  test "the preview is 404 for a private item, a malformed token or another purpose's token" do
    @route.update!(visibility: :private)
    urls = [
      shared_activity_preview_url(token_for(activities(:one))),
      shared_activity_preview_url("not-a-real-token"),
      shared_activity_preview_url(token_for(@activity, purpose: :something_else)),
      shared_planned_route_preview_url(token_for(@route)),
      shared_planned_route_preview_url("not-a-real-token"),
      shared_planned_route_preview_url(token_for(planned_routes(:shareable), purpose: :something_else))
    ]

    urls.each do |url|
      get url
      assert_response :not_found, url
    end
  end

  test "renders once while the inputs are unchanged and again when they change" do
    create_track(@activity)
    url = shared_activity_preview_url(token_for(@activity))
    rendered = -> { ActiveStorage::Blob.where(filename: "preview.png").count }

    assert_difference rendered, 1 do
      2.times { get url }
    end

    @activity.user.update!(map_hide_start_end_distance: 1000)
    assert_difference(rendered, 1) { get url }

    @activity.user.map_privacy_zones.create!(latitude: track_lat(30), longitude: MapTrackHelper::LNG, radius: 200)
    assert_difference(rendered, 1) { get url }

    @activity.update!(map_hidden: true)
    assert_difference(rendered, 1) { get url }

    @activity.update!(name: "Autre nom")
    assert_difference(rendered, 1) { get url }

    assert_equal 1, SharePreview.where(record: @activity).count
  end

  test "the og:image URL changes with the preview's content" do
    get shared_activity_url(token_for(@activity))
    before = meta("og:image")

    @activity.update!(name: "Autre nom")
    get shared_activity_url(token_for(@activity))

    assert_not_equal before, meta("og:image")
  end
end
