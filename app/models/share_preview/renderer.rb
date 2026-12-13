# Pango finds fonts through fontconfig, as on the Linux servers. On macOS its
# CoreText backend aborts in forked processes (parallel test workers).
ENV["PANGOCAIRO_BACKEND"] ||= "fc"
require "vips"

# Draws a SharePreview::Card as a 1200×630 PNG in the light theme's colours.
# Built from vips primitives: Active Storage blocks vips' SVG loader (an
# untrusted one), so the trace is a dilated line mask and the sport icons are
# pre-rendered lucide masks.
class SharePreview::Renderer
  WIDTH = 1200
  HEIGHT = 630
  MARGIN = 80

  BACKGROUND = [ 249, 249, 249 ].freeze # --color-base-100
  INK = [ 23, 23, 23 ].freeze           # --color-base-content
  MUTED = [ 110, 110, 110 ].freeze      # base-content at 60%
  ACCENT = [ 246, 153, 0 ].freeze       # --color-primary, as ConfigurationsController's map_accent

  FONT = "DejaVu Sans"
  # The trace is drawn at twice the size and shrunk, which antialiases it.
  SUPERSAMPLE = 2
  TRACE_RADIUS = 5

  def initialize(card)
    @card = card
  end

  def to_png
    canvas = Vips::Image.black(WIDTH, HEIGHT, bands: 3).linear(1, BACKGROUND).cast(:uchar)
    canvas = @card.kind == :map ? draw_map(canvas) : draw_stats(canvas)
    canvas.pngsave_buffer
  end

  private

  def draw_map(canvas)
    canvas = paint(canvas, trace_mask, ACCENT)
    paint(canvas, text("Velo", size: 32, bold: true), MUTED, x: MARGIN / 2, y: HEIGHT - MARGIN / 2 - 32)
  end

  def draw_stats(canvas)
    canvas = paint(canvas, text("Velo", size: 40, bold: true), ACCENT, x: MARGIN, y: 64)
    canvas = paint(canvas, icon_mask(88), ACCENT, x: MARGIN, y: 176)
    canvas = paint(canvas, title_mask, INK, x: MARGIN + 116, y: 180)

    x = MARGIN
    @card.metrics.each do |label, value|
      label, value = text(label, size: 26), text(value, size: 60, bold: true)
      canvas = paint(canvas, label, MUTED, x:, y: 420)
      canvas = paint(canvas, value, INK, x:, y: 460)
      x += [ label.width, value.width ].max + 72
    end

    paint(canvas, Vips::Image.black(WIDTH, 14).linear(1, 255).cast(:uchar), ACCENT, x: 0, y: HEIGHT - 14)
  end

  # Blends `colour` into the canvas through a one-band mask placed at x, y.
  def paint(canvas, mask, colour, x: 0, y: 0)
    mask = mask.embed(x, y, WIDTH, HEIGHT) unless mask.width == WIDTH && mask.height == HEIGHT && x.zero? && y.zero?
    alpha = mask.cast(:float) / 255
    (canvas * (alpha.linear(-1, 1)) + alpha * colour).cast(:uchar)
  end

  def text(string, size:, bold: false, width: nil)
    options = { font: [ FONT, ("Bold" if bold), size ].compact.join(" "), dpi: 72 }
    options.merge!(width:, wrap: :word) if width
    Vips::Image.text(ERB::Util.html_escape(string), **options)
  end

  # At most two lines; a longer name is cut.
  def title_mask
    mask = text(@card.title.truncate(80), size: 60, bold: true, width: WIDTH - MARGIN * 2 - 116)
    mask.crop(0, 0, mask.width, [ mask.height, 150 ].min)
  end

  def icon_mask(size)
    icon = Vips::Image.new_from_file(Rails.root.join("app/assets/images/share_preview/#{@card.sport_icon_name}.png").to_s)
    icon.extract_band(3).resize(size.to_f / icon.width)
  end

  def trace_mask
    width, height = WIDTH * SUPERSAMPLE, HEIGHT * SUPERSAMPLE
    lines = project(@card.lines, width, height, MARGIN * SUPERSAMPLE)
    mask = Vips::Image.black(width, height).mutate do |image|
      lines.each { |line| line.each_cons(2) { |(x1, y1), (x2, y2)| image.draw_line!(255, x1, y1, x2, y2) } }
    end
    mask.morph(brush(TRACE_RADIUS * SUPERSAMPLE), :dilate).shrink(SUPERSAMPLE, SUPERSAMPLE).cast(:uchar)
  end

  def brush(radius)
    Vips::Image.new_from_array(Array.new(radius * 2 + 1) do |row|
      Array.new(radius * 2 + 1) { |column| Math.hypot(row - radius, column - radius) <= radius ? 255 : 128 }
    end)
  end

  # Web Mercator, fitted and centred inside the margin; points falling on the
  # same pixel are dropped.
  def project(lines, width, height, margin)
    mercator = lines.map { |line| line.map { |lng, lat| [ lng, Math.log(Math.tan(Math::PI / 4 + lat * Math::PI / 360)) * 180 / Math::PI ] } }
    xs, ys = mercator.flatten(1).transpose
    min_x, max_x = xs.minmax
    min_y, max_y = ys.minmax
    scale = [ (width - 2 * margin) / [ max_x - min_x, 1e-9 ].max, (height - 2 * margin) / [ max_y - min_y, 1e-9 ].max ].min
    offset_x = (width - (max_x - min_x) * scale) / 2
    offset_y = (height - (max_y - min_y) * scale) / 2

    mercator.map do |line|
      line.map { |x, y| [ (offset_x + (x - min_x) * scale).round, (height - offset_y - (y - min_y) * scale).round ] }.chunk_while { _1 == _2 }.map(&:first)
    end
  end
end
