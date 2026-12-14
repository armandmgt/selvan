# The Web Mercator window of a map card: the traces fitted and centred in a
# width × height area. World coordinates run from 0 to 1 on both axes, y down,
# as in XYZ map tiles.
class SharePreview::Viewport
  # Closer than this, a short trace would only show a few streets.
  MAX_SCALE = 256 * 2**16

  attr_reader :width, :height, :scale

  def initialize(lines, width:, height:, padding:)
    @width, @height = width, height
    xs, ys = lines.flatten(1).map { |lng, lat| world(lng, lat) }.transpose
    (min_x, max_x), (min_y, max_y) = xs.minmax, ys.minmax
    @scale = [ (width - 2 * padding) / [ max_x - min_x, 1e-12 ].max, (height - 2 * padding) / [ max_y - min_y, 1e-12 ].max, MAX_SCALE ].min
    @center_x, @center_y = (min_x + max_x) / 2, (min_y + max_y) / 2
  end

  def pixel(lng, lat)
    x, y = world(lng, lat)
    [ (x - @center_x) * @scale + width / 2.0, (y - @center_y) * @scale + height / 2.0 ]
  end

  # The world coordinates of the area's top-left corner.
  def origin = [ @center_x - width / 2.0 / @scale, @center_y - height / 2.0 / @scale ]

  private

  def world(lng, lat)
    sin = Math.sin(lat * Math::PI / 180)
    [ (lng + 180) / 360.0, 0.5 - Math.log((1 + sin) / (1 - sin)) / (4 * Math::PI) ]
  end
end
