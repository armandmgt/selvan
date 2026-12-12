module Mcp
  module Tools
    class GetPlannedRoute < Mcp::Tool
      tool_name "get_planned_route"
      title "Planned route"
      description <<~TEXT.squish
        One planned route: its summary, visibility, waypoints as [lng, lat] pairs, and share_url, which
        is null unless the route is shareable or public. #{PlannedRouteRepresentation::DESCRIPTION}
        path_detail adds path, a list of [lng, lat, alt_m] along the routed line: none (default) leaves it
        out, low gives about #{PATH_BUDGETS["low"]} points, high about #{PATH_BUDGETS["high"]}.
        Use low unless you have to draw or edit the line.
      TEXT
      annotations read_only_hint: true, idempotent_hint: true, open_world_hint: false

      input_schema(
        type: "object",
        properties: {
          id: { type: "integer", description: "The route's id, from list_planned_routes." },
          path_detail: PATH_DETAIL_SCHEMA
        },
        required: %w[id],
        additionalProperties: false
      )

      output_schema(PlannedRouteRepresentation::DETAIL_SCHEMA)

      def self.call(id:, path_detail: "none", server_context:)
        route = Current.user.planned_routes.find_by(id:)
        return error(:not_found, "No planned route #{id}. list_planned_routes gives the rider's route ids.") unless route

        result(PlannedRouteRepresentation.detail(route, path_detail:))
      end
    end
  end
end
