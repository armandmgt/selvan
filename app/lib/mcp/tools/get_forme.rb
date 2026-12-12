module Mcp
  module Tools
    class GetForme < Mcp::Tool
      tool_name "get_forme"
      title "Forme"
      description <<~TEXT.squish
        The rider's training load curve over a window ending today, across all sports: each day's load
        (the sum of that day's effort scores), fitness (42-day average of load), fatigue (7-day average)
        and form (fitness minus fatigue). today repeats the last day. Days are Europe/Paris calendar days.
        unscored_activities_count is how many activities in the window have no effort score (no heart
        rate or power, or no threshold set), so the curve leaves them out.
      TEXT
      annotations read_only_hint: true, idempotent_hint: true, open_world_hint: false

      input_schema(
        type: "object",
        properties: { window: { type: "string", enum: Forme::WINDOWS.keys, default: Forme::DEFAULT_WINDOW } },
        additionalProperties: false
      )

      figures = { date: { type: "string", format: "date" }, fitness: { type: "number" }, fatigue: { type: "number" },
                  form: { type: "number" } }
      day = { **figures, load: { type: "number" } }

      output_schema(
        type: "object",
        properties: {
          window: { type: "string", enum: Forme::WINDOWS.keys },
          today: { type: "object", properties: figures, required: figures.keys.map(&:to_s), additionalProperties: false },
          days: { type: "array", items: { type: "object", properties: day, required: day.keys.map(&:to_s), additionalProperties: false } },
          unscored_activities_count: { type: "integer" }
        },
        required: %w[window today days unscored_activities_count],
        additionalProperties: false
      )

      def self.call(window: Forme::DEFAULT_WINDOW, server_context:)
        forme = Forme.new(Current.user, window:)
        days = forme.days.map do |day|
          { date: day.date.iso8601, load: day.load.round, fitness: day.fitness.round(1), fatigue: day.fatigue.round(1),
            form: day.form.round(1) }
        end

        result(window: forme.window, today: days.last.except(:load), days:,
               unscored_activities_count: forme.unscored_activities_count)
      end
    end
  end
end
