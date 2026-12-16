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
  MAP_HEIGHT = 400

  BACKGROUND = [ 249, 249, 249 ].freeze # --color-base-100
  INK = [ 23, 23, 23 ].freeze           # --color-base-content
  MUTED = [ 110, 110, 110 ].freeze      # base-content at 60%
  ACCENT = [ 246, 153, 0 ].freeze       # --color-primary, as ConfigurationsController's map_accent
  ACCENT_FAINT = [ 253, 226, 186 ].freeze
  TINT = [ 255, 236, 204 ].freeze
  DIVIDER = [ 230, 210, 180 ].freeze
  PANEL = [ 255, 255, 255 ].freeze

  FONT = "DejaVu Sans"
  # The trace is drawn at twice the size and shrunk, which antialiases it.
  SUPERSAMPLE = 2
  TRACE_RADIUS = 5

  def initialize(card)
    @card = card
  end

  def to_png
    canvas = @card.kind == :map ? draw_map(plain_background) : draw_stats(background)
    canvas.pngsave_buffer
  end

  # False when the map card had to go without its basemap, so it is drawn
  # again on the next request.
  def complete? = @complete != false

  private

  def plain_background = Vips::Image.black(WIDTH, HEIGHT, bands: 3).linear(1, BACKGROUND).cast(:uchar)

  def draw_map(canvas)
    viewport = SharePreview::Viewport.new(@card.lines, width: WIDTH, height: MAP_HEIGHT, padding: 48)
    canvas = draw_basemap(canvas, viewport) if SharePreview::Basemap.enabled?
    trace = trace_mask(viewport)
    canvas = paint(canvas, trace.morph(brush(4), :dilate), BACKGROUND)
    canvas = paint(canvas, trace, ACCENT)
    canvas = paint(canvas, solid(WIDTH, HEIGHT - MAP_HEIGHT), PANEL, x: 0, y: MAP_HEIGHT)
    canvas = paint(canvas, solid(WIDTH, 2), DIVIDER, x: 0, y: MAP_HEIGHT)
    canvas = draw_pill(canvas, @card.sport_label, x: MARGIN, y: MAP_HEIGHT + 30)
    canvas = paint(canvas, text(@card.title.truncate(38), size: 44, bold: true), INK, x: MARGIN, y: MAP_HEIGHT + 96)
    canvas = paint(canvas, text(@card.stat_values.join("  ·  "), size: 30), MUTED, x: MARGIN, y: MAP_HEIGHT + 156)
    wordmark = text("Selvan", size: 36, bold: true)
    canvas = paint(canvas, wordmark, ACCENT, x: WIDTH - MARGIN - wordmark.width, y: MAP_HEIGHT + 36)
    paint(canvas, solid(WIDTH, 14), ACCENT, x: 0, y: HEIGHT - 14)
  end

  def draw_stats(canvas)
    canvas = paint(canvas, icon_mask(520), ACCENT_FAINT, x: WIDTH - 470, y: 40)
    canvas = paint(canvas, text("Selvan", size: 36, bold: true), ACCENT, x: MARGIN, y: 64)
    canvas = draw_pill(canvas, @card.sport_label, x: MARGIN, y: 150)
    canvas = paint(canvas, title_mask, INK, x: MARGIN, y: 222)
    canvas = draw_metrics(canvas, y: 430)
    paint(canvas, solid(WIDTH, 14), ACCENT, x: 0, y: HEIGHT - 14)
  end

  def draw_basemap(canvas, viewport)
    map = SharePreview::Basemap.new(viewport).image
    return canvas.tap { @complete = false } unless map

    canvas = canvas.insert(map, 0, 0)
    credit = text(SharePreview::Basemap::ATTRIBUTION, size: 15)
    x, y = WIDTH - credit.width - 12, MAP_HEIGHT - credit.height - 8
    canvas = paint(canvas, solid(credit.width + 12, credit.height + 6).linear(0.75, 0).cast(:uchar), BACKGROUND, x: x - 6, y: y - 3)
    paint(canvas, credit, MUTED, x:, y:)
  end

  def draw_pill(canvas, label, x:, y:)
    icon = icon_mask(30)
    label = text(label.upcase, size: 24, bold: true)
    height = 52
    width = 20 + icon.width + 12 + label.width + 24
    pill = Vips::Image.black(width, height).mutate do |image|
      image.draw_rect!(255, height / 2, 0, width - height, height, fill: true)
      image.draw_circle!(255, height / 2, height / 2, height / 2, fill: true)
      image.draw_circle!(255, width - height / 2 - 1, height / 2, height / 2, fill: true)
    end
    canvas = paint(canvas, pill, ACCENT, x:, y:)
    canvas = paint(canvas, icon, BACKGROUND, x: x + 20, y: y + (height - icon.height) / 2)
    paint(canvas, label, BACKGROUND, x: x + 20 + icon.width + 12, y: y + (height - label.height) / 2)
  end

  def draw_metrics(canvas, y:)
    x = MARGIN
    @card.metrics.each_with_index do |(label, value), index|
      canvas = paint(canvas, solid(3, 104), DIVIDER, x: x - 36, y: y + 6) if index.positive?
      value, label = text(value, size: 64, bold: true), text(label.upcase, size: 22, bold: true)
      canvas = paint(canvas, value, INK, x:, y:)
      canvas = paint(canvas, label, MUTED, x:, y: y + value.height + 14)
      x += [ label.width, value.width ].max + 72
    end
    canvas
  end

  def background
    tint = Vips::Image.xyz(WIDTH, HEIGHT).then { (it[0] + it[1] * 1.5) / (WIDTH + HEIGHT * 1.5) }
    base = Vips::Image.black(WIDTH, HEIGHT, bands: 3).linear(1, BACKGROUND)
    (base + tint * (Vips::Image.black(WIDTH, HEIGHT, bands: 3).linear(1, TINT) - base)).cast(:uchar)
  end

  def solid(width, height) = Vips::Image.black(width, height).linear(1, 255).cast(:uchar)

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
    mask = text(@card.title.truncate(80), size: 64, bold: true, width: WIDTH - MARGIN * 2 - 260)
    mask.crop(0, 0, mask.width, [ mask.height, 150 ].min)
  end

  def icon_mask(size)
    icon = Vips::Image.new_from_file(Rails.root.join("app/assets/images/share_preview/#{@card.sport_icon_name}.png").to_s)
    icon.extract_band(3).resize(size.to_f / icon.width)
  end

  def trace_mask(viewport)
    width, height = WIDTH * SUPERSAMPLE, viewport.height * SUPERSAMPLE
    lines = @card.lines.map do |line|
      line.map { |lng, lat| viewport.pixel(lng, lat).map { (it * SUPERSAMPLE).round } }.chunk_while { _1 == _2 }.map(&:first)
    end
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
end
