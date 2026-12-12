module Mcp
  module Tools
    class GetActivityStreams < Mcp::Tool
      SERIES = {
        elapsed_s: :elapsed_s, distance_m: :distance, altitude_m: :altitude, speed_mps: :speed,
        cadence_rpm: :cadence, power_w: :power, heart_rate_bpm: :heart_rate
      }.freeze

      tool_name "get_activity_streams"
      title "Activity streams"
      description <<~TEXT.squish
        An activity's sensor series, sampled with one uniform stride to at most #{ActivityStreams::MAX_POINTS}
        points and aligned: index i of every array is the same moment, elapsed_s seconds after the start.
        Null where a sensor had no value. No coordinates: get_activity has the path. Large; call it only
        when the rider asks for detailed analysis (pacing, drift, intervals), not for a summary.
      TEXT
      annotations read_only_hint: true, idempotent_hint: true, open_world_hint: false

      input_schema(
        type: "object",
        properties: { id: { type: "integer", description: "The activity's id, from list_activities." } },
        required: %w[id],
        additionalProperties: false
      )

      output_schema(
        type: "object",
        properties: SERIES.keys.index_with { |key| { type: "array", items: key == :elapsed_s ? { type: "integer" } : nullable(type: "number") } },
        required: SERIES.keys.map(&:to_s),
        additionalProperties: false
      )

      def self.call(id:, server_context:)
        activity = Current.user.activities.find_by(id:)
        return error(:not_found, "No activity #{id}. list_activities gives the rider's activity ids.") unless activity

        streams = ActivityStreams.new(activity).to_h
        result(SERIES.transform_values { streams.fetch(it) })
      end
    end
  end
end
