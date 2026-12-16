module Mcp
  module Tools
    class UpdatePlannedRoute < Mcp::PlannedRouteWriteTool
      tool_name "update_planned_route"
      title "Update planned route"
      description <<~TEXT.squish
        Changes only the fields sent. BRouter re-routes only when waypoints or sport are sent and differ, and
        only those updates count toward the limit of #{ROUTING_LIMIT.to} routings every
        #{ROUTING_LIMIT.within.in_minutes.to_i} minutes per rider, shared with create_planned_route.
        Returns the route and url, its page in Selvan. #{PlannedRouteRepresentation::DESCRIPTION}
      TEXT
      annotations read_only_hint: false, destructive_hint: false, idempotent_hint: true, open_world_hint: false
      required_scope "planned_routes:write"

      input_schema(
        type: "object",
        properties: {
          id: { type: "integer", description: "The route's id, from list_planned_routes." },
          name: NAME_SCHEMA, sport: SPORT_SCHEMA, waypoints: WAYPOINTS_SCHEMA,
          tags: TAGS_SCHEMA.merge(description: "#{TAGS_SCHEMA[:description]} Leave it out to keep the current tags.")
        },
        required: %w[id],
        additionalProperties: false
      )

      output_schema(PlannedRouteRepresentation::SAVED_SCHEMA)

      def self.call(id:, server_context:, **changes)
        route = Current.user.planned_routes.find_by(id:)
        return error(:not_found, "No planned route #{id}. list_planned_routes gives the rider's route ids.") unless route

        route.assign_attributes(changes.slice(:name, :sport, :waypoints, :tags))
        save_routed(route)
      end
    end
  end
end
