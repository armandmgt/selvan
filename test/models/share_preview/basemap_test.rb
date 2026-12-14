require "test_helper"

class SharePreview::BasemapTest < ActiveSupport::TestCase
  TILES = %r{\Ahttps://api\.maptiler\.com/maps/dataviz-light/256/(\d+)/(\d+)/(\d+)@2x\.png\?key=test-key\z}
  TILE_PATH = %r{/(\d+)/(\d+)/(\d+)@2x\.png\z}
  TILE_COLOUR = [ 40, 120, 200 ].freeze

  setup do
    @activity = activities(:shareable)
    create_track(@activity)
    SharePreview::Basemap.api_key = "test-key"
  end

  teardown { SharePreview::Basemap.api_key = nil }

  def tile_png = Vips::Image.black(512, 512, bands: 3).linear(1, TILE_COLOUR).cast(:uchar).pngsave_buffer

  def render(card = SharePreview::Card.new(@activity)) = Vips::Image.new_from_buffer(card.render, "")

  test "the map card is drawn over MapTiler tiles covering the trace" do
    stub_request(:get, TILES).to_return(body: tile_png, headers: { "Content-Type" => "image/png" })

    image = render

    assert_equal TILE_COLOUR, image.getpoint(10, 10).map(&:round)
    zooms = WebMock::RequestRegistry.instance.requested_signatures.hash.keys.map { it.uri.path[TILE_PATH, 1].to_i }
    assert_equal 1, zooms.uniq.size
    assert_operator zooms.size, :<=, 12
  end

  test "each point of the trace lies on the tile that holds it" do
    stub_request(:get, TILES).to_return do |request|
      _, x, y = request.uri.path.match(TILE_PATH).captures.map(&:to_i)
      { body: Vips::Image.black(512, 512, bands: 3).linear(1, [ x % 256, y % 256, 0 ]).cast(:uchar).pngsave_buffer }
    end
    lines = SharePreview::Card.new(@activity).lines
    viewport = SharePreview::Viewport.new(lines, width: 1200, height: 400, padding: 48)
    map = SharePreview::Basemap.new(viewport).image
    zoom = WebMock::RequestRegistry.instance.requested_signatures.hash.keys.first.uri.path[TILE_PATH, 1].to_i

    lines.flatten(1).each_slice(10).map(&:first).each do |lng, lat|
      tile_x = ((lng + 180) / 360 * 2**zoom).floor
      tile_y = ((1 - Math.log(Math.tan(lat * Math::PI / 180) + 1 / Math.cos(lat * Math::PI / 180)) / Math::PI) / 2 * 2**zoom).floor
      x, y = viewport.pixel(lng, lat).map(&:round)
      assert_equal [ tile_x % 256, tile_y % 256 ], map.getpoint(x, y).first(2).map(&:round)
    end
  end

  test "a failed tile leaves the plain background and the preview is drawn again next time" do
    stub_request(:get, TILES).to_return(status: 500).then.to_return(body: tile_png)

    image = SharePreview.image_for(SharePreview::Card.new(@activity))
    assert_equal [ 249, 249, 249 ], Vips::Image.new_from_buffer(image.download, "").getpoint(10, 10).map(&:round)
    assert_equal "", SharePreview.sole.digest

    assert_difference -> { ActiveStorage::Blob.count }, 1 do
      SharePreview.image_for(SharePreview::Card.new(@activity.reload))
    end
    assert_equal SharePreview::Card.new(@activity).digest, SharePreview.sole.digest
  end

  test "without a key, no tile is requested" do
    SharePreview::Basemap.api_key = nil

    assert_equal [ 249, 249, 249 ], render.getpoint(10, 10).map(&:round)
    assert_not_requested :get, TILES
  end

  test "the viewport fits and centres the trace inside the padding" do
    lines = SharePreview::Card.new(@activity).lines
    viewport = SharePreview::Viewport.new(lines, width: 1200, height: 400, padding: 48)

    xs, ys = lines.flatten(1).map { viewport.pixel(*it) }.transpose
    assert_in_delta 600, (xs.min + xs.max) / 2, 1
    assert_in_delta 200, (ys.min + ys.max) / 2, 1
    assert(xs.min >= 47.9 && xs.max <= 1152.1 && ys.min >= 47.9 && ys.max <= 352.1)
    assert(xs.max - xs.min > 1103 || ys.max - ys.min > 303)
  end
end
