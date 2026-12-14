# What the Aperçu of a shared Activity or Planned route shows to someone
# signed out: its title, a stats line and either the visible trace (map card)
# or the stats themselves (stats card). Only what the share page itself shows
# to a signed-out viewer may go in here: an Activity's geometry comes from a
# viewer-less MapVisibility, and its stats never include heart rate or power.
class SharePreview::Card
  # Bump when the drawing changes, so stored previews are rendered again.
  VERSION = 3

  attr_reader :record

  def initialize(record)
    @record = record
  end

  def activity? = record.is_a?(Activity)

  def title
    activity? ? record.name.presence || "Activité" : record.name
  end

  def sport_label = I18n.t("activity.sport.#{record.sport}")

  def sport_icon_name = record.sport_icon_name

  # [[label, value], …] for the stats card, in description order.
  def metrics
    stats.map { |key, value| [ I18n.t("activity.metric.#{key}"), value ] }
  end

  def stat_values = stats.map { |key, value| key == :elevation_gain ? "#{value} D+" : value }

  def description
    [ (sport_label if activity?), *stat_values ].compact.join(" · ")
  end

  # The visible trace as [[lng, lat], …] runs, never bridged across a hidden portion.
  def lines
    @lines ||=
      if activity? then MapVisibility.new(record, viewer: nil).visible_lines
      elsif record.path then [ record.path.points.map { [ it.x, it.y ] } ]
      else []
      end
  end

  def kind = lines.any? ? :map : :stats

  def digest
    @digest ||= Digest::SHA256.hexdigest([ VERSION, kind, title, description, sport_icon_name, lines ].to_json).first(16)
  end

  def render = SharePreview::Renderer.new(self).to_png

  private

  def stats
    distance, elevation_gain = activity? ? [ record.distance, record.total_elevation_gain ] : [ record.distance_meters, record.elevation_gain_meters ]
    {
      distance: ("#{number(distance / 1000.0, precision: 1)} km" if distance),
      elevation_gain: ("#{number(elevation_gain, precision: 0)} m" if elevation_gain),
      moving_time: (duration(record.active_time_duration) if activity?)
    }.compact
  end

  def number(value, precision:)
    ActiveSupport::NumberHelper.number_to_rounded(value, precision:, delimiter: " ", separator: ",")
  end

  def duration(duration)
    total_minutes = duration.to_i / 60
    hours, minutes = total_minutes.divmod(60)
    hours.zero? ? "#{minutes} min" : "#{hours} h #{minutes.to_s.rjust(2, '0')}"
  end
end
