module Mcp
  module Tools
    class ListActivities < Mcp::Tool
      PAGE_SIZE = 30

      tool_name "list_activities"
      title "Activities"
      description <<~TEXT.squish
        The rider's activities, newest first, #{PAGE_SIZE} at most per page. Pass next_cursor back as cursor
        for the next page; it is null on the last one. Each row is a summary: call get_activity for an
        activity's efforts, zones and path. #{ActivitySummary::DESCRIPTION}
      TEXT
      annotations read_only_hint: true, idempotent_hint: true, open_world_hint: false

      input_schema(
        type: "object",
        properties: {
          limit: { type: "integer", minimum: 1, maximum: PAGE_SIZE, default: PAGE_SIZE },
          cursor: { type: "string", description: "The next_cursor of the previous page." }
        },
        additionalProperties: false
      )

      output_schema(
        type: "object",
        properties: {
          activities: { type: "array", items: ActivitySummary::SCHEMA },
          next_cursor: nullable(type: "string")
        },
        required: %w[activities next_cursor],
        additionalProperties: false
      )

      def self.call(limit: PAGE_SIZE, cursor: nil, server_context:)
        unless cursor.nil? || valid_cursor?(cursor)
          return error(:validation_failed, "Unknown cursor. Pass next_cursor exactly as a previous page returned it, or none for the first page.")
        end

        set = Current.user.activities.select(Activity.column_names - [ "path" ]).order(start_time: :desc, id: :desc)
        page = Pagy::Keyset.new(set, limit:, page: cursor)
        activities = page.records
        averages = ActivitySummary.sensor_averages(activities.map(&:id))

        result(
          activities: activities.map do |activity|
            avg_power, avg_heart_rate = averages[activity.id]
            ActivitySummary.call(activity, avg_power:, avg_heart_rate:)
          end,
          next_cursor: page.next
        )
      end

      # The keyset's cutoff, [start_time, id]. Pagy reads anything else as the first page.
      def self.valid_cursor?(cursor)
        start_time, id = Pagy::Keyset.decode(cursor)
        id.is_a?(Integer) && start_time.is_a?(String) && Time.zone.parse(start_time).present?
      rescue ArgumentError, TypeError
        false
      end

      private_class_method :valid_cursor?
    end
  end
end
