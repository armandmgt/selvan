module Mcp
  module Tools
    class GetActivity < Mcp::Tool
      PATH_BUDGETS = { "low" => 200, "high" => 1_000 }.freeze

      tool_name "get_activity"
      title "Activity"
      description <<~TEXT.squish
        One activity in full: its summary, description, gear, effort score, time in each heart-rate and
        power zone, best efforts and segment efforts. #{ActivitySummary::DESCRIPTION}
        A best effort has either distance_m (fastest time over that distance) or duration_s (highest
        avg_power_w over that duration); rank 1 is the rider's record, 2 and 3 the next best, null off the podium.
        start_s and end_s are seconds from the start, as in get_activity_streams.
        effort_score.band is one of #{ActivityEffortScore::EFFORT_BANDS.map(&:last).join(", ")} against the
        rider's recent activities, or null; effort_score.source is heart_rate or power.
        gear.kind is one of #{Gear.kinds.keys.join(", ")}.
        path_detail adds path, a list of [lng, lat, alt_m]: none (default) leaves it out, low gives about
        #{PATH_BUDGETS["low"]} points, high about #{PATH_BUDGETS["high"]}. Use low unless you have to draw or edit the line.
      TEXT
      annotations read_only_hint: true, idempotent_hint: true, open_world_hint: false

      input_schema(
        type: "object",
        properties: {
          id: { type: "integer", description: "The activity's id, from list_activities." },
          path_detail: { type: "string", enum: %w[none low high], default: "none" }
        },
        required: %w[id],
        additionalProperties: false
      )

      zone = ->(unit) do
        properties = { zone: { type: "integer" }, "min_#{unit}": { type: "number" }, "max_#{unit}": nullable(type: "number"),
                       time_s: { type: "integer" }, percent: { type: "integer" } }
        nullable(type: "array", items: { type: "object", properties:, required: properties.keys.map(&:to_s),
                                         additionalProperties: false })
      end
      best_effort = { distance_m: { type: "number" }, duration_s: { type: "integer" }, elapsed_time_s: { type: "number" },
                      avg_power_w: nullable(type: "number"), rank: nullable(type: "integer"),
                      start_s: nullable(type: "integer"), end_s: nullable(type: "integer") }
      segment_effort = { name: { type: "string" }, elapsed_time_s: { type: "number" }, rank: nullable(type: "integer"),
                         start_s: nullable(type: "integer"), end_s: nullable(type: "integer") }
      detail = {
        description: nullable(type: "string"),
        gear: nullable(type: "object", properties: { id: { type: "integer" }, name: { type: "string" },
                                                     kind: { type: "string", enum: Gear.kinds.keys } },
                       required: %w[id name kind], additionalProperties: false),
        effort_score: nullable(type: "object",
                               properties: { value: { type: "number" }, band: nullable(type: "string"),
                                             source: { type: "string", enum: %w[heart_rate power] } },
                               required: %w[value band source], additionalProperties: false),
        heart_rate_zones: zone.("bpm"),
        power_zones: zone.("w"),
        best_efforts: { type: "array", items: {
          type: "object", properties: best_effort, additionalProperties: false,
          required: (best_effort.keys - %i[distance_m duration_s]).map(&:to_s),
          oneOf: [ { required: %w[distance_m] }, { required: %w[duration_s] } ]
        } },
        segment_efforts: { type: "array", items: { type: "object", properties: segment_effort,
                                                   required: segment_effort.keys.map(&:to_s), additionalProperties: false } }
      }

      output_schema(
        type: "object",
        properties: {
          **ActivitySummary::PROPERTIES, **detail,
          path: nullable(type: "array", items: { type: "array", prefixItems: [ { type: "number" }, { type: "number" }, nullable(type: "integer") ],
                                                 minItems: 3, maxItems: 3 })
        },
        required: (ActivitySummary::PROPERTIES.keys + detail.keys).map(&:to_s),
        additionalProperties: false
      )

      def self.call(id:, path_detail: "none", server_context:)
        activity = Current.user.activities.find_by(id:)
        return error(:not_found, "No activity #{id}. list_activities gives the rider's activity ids.") unless activity

        user = activity.user
        elapsed_at = activity.located_elapsed_seconds.method(:[])
        offset = ->(index) { elapsed_at.(index) if index }

        object = {
          **ActivitySummary.call(activity, avg_power: activity.avg_power, avg_heart_rate: activity.avg_heart_rate),
          description: activity.description,
          gear: activity.gear&.then { { id: it.id, name: it.name, kind: it.kind } },
          effort_score: activity.effort_score && {
            value: activity.effort_score.to_f, band: activity.effort_band&.to_s, source: activity.effort_score_source
          },
          heart_rate_zones: zones(activity.heart_rate_zone_distribution(user.max_heart_rate), unit: "bpm", source: "bpm"),
          power_zones: zones(activity.power_zone_distribution(user.ftp), unit: "w", source: "watts"),
          best_efforts: best_efforts(activity, offset),
          segment_efforts: activity.segment_efforts.includes(:segment).sort_by(&:start_index).map do |effort|
            { name: effort.segment.name, elapsed_time_s: whole(effort.elapsed_seconds), rank: effort.rank,
              start_s: offset.(effort.start_index), end_s: offset.(effort.end_index) }
          end
        }
        object[:path] = path(activity, PATH_BUDGETS.fetch(path_detail)) if PATH_BUDGETS.key?(path_detail)

        result(object)
      end

      def self.zones(distribution, unit:, source:)
        distribution&.map do |zone|
          { zone: zone[:index] + 1, "min_#{unit}": zone[:"min_#{source}"], "max_#{unit}": zone[:"max_#{source}"],
            time_s: zone[:seconds].round, percent: zone[:percent] }
        end
      end

      def self.best_efforts(activity, offset)
        activity.best_efforts.kept.sort_by { [ it.power? ? 1 : 0, it.power? ? it.elapsed_seconds : it.meters ] }.map do |effort|
          measure = effort.power? ? { duration_s: effort.elapsed_seconds.to_i } : { distance_m: whole(effort.meters) }
          { **measure, elapsed_time_s: whole(effort.elapsed_seconds), avg_power_w: effort.average_power&.then { whole(it) },
            rank: effort.rank, start_s: offset.(effort.start_index), end_s: offset.(effort.end_index) }
        end
      end

      def self.path(activity, max_points)
        points = activity.activity_data_points.where.not(location: nil).order(:recorded_at, :id)
                         .pluck(Arel.sql("ST_X(location::geometry)"), Arel.sql("ST_Y(location::geometry)"), :altitude)
        PathSimplifier.call(points.map { |lng, lat, altitude| [ lng, lat, altitude&.to_f ] }, max_points:).presence
      end

      # Keeps whole numbers integers in the JSON (1500, not 1500.0) and anything else to the tenth.
      def self.whole(value)
        rounded = value.to_f.round(1)
        rounded == rounded.to_i ? rounded.to_i : rounded
      end

      private_class_method :zones, :best_efforts, :path, :whole
    end
  end
end
