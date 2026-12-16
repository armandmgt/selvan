module Mcp
  module Tools
    class CreatePlannedRoute < Mcp::PlannedRouteWriteTool
      tool_name "create_planned_route"
      title "Create planned route"
      description <<~TEXT.squish
        Routes a new planned route through the waypoints with BRouter and saves it, private to the rider.
        Returns the route and url, its page in Selvan. #{PlannedRouteRepresentation::DESCRIPTION}
        Limited to #{ROUTING_LIMIT.to} routings every #{ROUTING_LIMIT.within.in_minutes.to_i} minutes per rider,
        shared with update_planned_route.
      TEXT
      annotations read_only_hint: false, destructive_hint: false, idempotent_hint: false, open_world_hint: false
      required_scope "planned_routes:write"

      input_schema(
        type: "object",
        properties: { name: NAME_SCHEMA, sport: SPORT_SCHEMA, waypoints: WAYPOINTS_SCHEMA, tags: TAGS_SCHEMA },
        required: %w[name sport waypoints],
        additionalProperties: false
      )

      output_schema(PlannedRouteRepresentation::SAVED_SCHEMA)

      def self.call(name:, sport:, waypoints:, tags: [], server_context:)
        save_routed(Current.user.planned_routes.new(name:, sport:, waypoints:, tags:, visibility: "private"))
      end
    end
  end
end
