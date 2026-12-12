# The figures every activity tool returns for an activity: one row of list_activities,
# and the head of get_activity.
module Mcp
  module ActivitySummary
    DESCRIPTION = <<~TEXT.squish.freeze
      sport is one of #{Activity.sports.keys.join(", ")}.
      visibility is one of #{Activity.visibilities.keys.join(", ")}.
      avg_power_w and avg_heart_rate_bpm are null without that sensor.
    TEXT

    nullable = ->(type) { { type: [ type, "null" ] } }
    PROPERTIES = {
      id: { type: "integer" },
      name: { type: "string" },
      sport: { type: "string", enum: Activity.sports.keys },
      start_time: { type: "string" },
      distance_m: nullable.("number"),
      moving_time_s: { type: "integer" },
      elapsed_time_s: { type: "integer" },
      elevation_gain_m: nullable.("number"),
      avg_speed_mps: nullable.("number"),
      avg_power_w: nullable.("integer"),
      avg_heart_rate_bpm: nullable.("integer"),
      location: { type: "string" },
      visibility: { type: "string", enum: Activity.visibilities.keys }
    }.freeze

    SCHEMA = { type: "object", properties: PROPERTIES, required: PROPERTIES.keys.map(&:to_s),
               additionalProperties: false }.freeze

    module_function

    # The sensor averages of many activities in one query: `{ activity_id => [power, heart_rate] }`.
    def sensor_averages(activity_ids)
      ActivityDataPoint.where(activity_id: activity_ids).group(:activity_id)
                       .pluck(:activity_id, Arel.sql("ROUND(AVG(power))"), Arel.sql("ROUND(AVG(heart_rate))"))
                       .to_h { |id, power, heart_rate| [ id, [ power&.to_i, heart_rate&.to_i ] ] }
    end

    def call(activity, avg_power:, avg_heart_rate:)
      moving_seconds = activity.moving_seconds

      {
        id: activity.id,
        name: activity.name,
        sport: activity.sport,
        start_time: activity.start_time.in_time_zone(Tool::TIME_ZONE).iso8601,
        distance_m: activity.distance&.to_f,
        moving_time_s: moving_seconds,
        elapsed_time_s: (activity.end_time - activity.start_time).to_i,
        elevation_gain_m: activity.total_elevation_gain&.to_f,
        avg_speed_mps: activity.distance&.positive? && moving_seconds.positive? ? (activity.distance / moving_seconds).to_f.round(3) : nil,
        avg_power_w: avg_power,
        avg_heart_rate_bpm: avg_heart_rate,
        location: activity.location,
        visibility: activity.visibility
      }
    end
  end
end
