# The map under a map card, stitched from MapTiler raster tiles. The tiles
# cover the same area the share page's map already loads in a visitor's
# browser, so fetching them reveals nothing the page doesn't.
class SharePreview::Basemap
  MAP_ID = "dataviz-light"
  TILE_SIZE = 512 # 256 tiles at @2x
  ATTRIBUTION = "© MapTiler © OpenStreetMap contributors"

  class Error < StandardError; end

  cattr_accessor :api_key, default: Rails.application.credentials.maptiler_api_key

  def self.enabled? = api_key.present?

  def initialize(viewport)
    @viewport = viewport
  end

  # A width × height sRGB image, or nil when a tile can't be fetched.
  def image
    zoom = Math.log2(@viewport.scale / TILE_SIZE).round.clamp(0, 18)
    tile_scale = TILE_SIZE * 2**zoom
    left, top = @viewport.origin.map { it * tile_scale }
    columns = (left / TILE_SIZE).floor..((left + @viewport.width * tile_scale / @viewport.scale) / TILE_SIZE).floor
    rows = (top / TILE_SIZE).floor..((top + @viewport.height * tile_scale / @viewport.scale) / TILE_SIZE).floor

    tiles = rows.flat_map { |y| columns.map { |x| Thread.new { tile(zoom, x, y) } } }.map(&:value)
    return if tiles.any?(&:nil?)

    resize = @viewport.scale / tile_scale
    Vips::Image.arrayjoin(tiles, across: columns.count).resize(resize)
      .embed(-((left - columns.first * TILE_SIZE) * resize).round, -((top - rows.first * TILE_SIZE) * resize).round,
             @viewport.width, @viewport.height, extend: :copy)
  end

  private

  def tile(zoom, x, y)
    count = 2**zoom
    return blank unless y.between?(0, count - 1)

    response = HTTParty.get("https://api.maptiler.com/maps/#{MAP_ID}/256/#{zoom}/#{x % count}/#{y}@2x.png",
                            query: { key: api_key }, headers: { "User-Agent" => "Velo" }, timeout: 5)
    raise Error, "HTTP #{response.code}" unless response.success?

    image = Vips::Image.new_from_buffer(response.body, "")
    image = image.flatten(background: 255) if image.has_alpha?
    image = image.colourspace(:srgb).cast(:uchar)
    image.bands == 1 ? image.bandjoin([ image, image ]) : image
  rescue Error, Vips::Error, Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError => error
    Rails.logger.warn("MapTiler tile #{zoom}/#{x}/#{y}: #{error.message}")
    nil
  end

  def blank = Vips::Image.black(TILE_SIZE, TILE_SIZE, bands: 3).linear(1, 255).cast(:uchar)
end
