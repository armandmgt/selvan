module Mcp
  module Tools
    class ListPlannedRoutes < Mcp::Tool
      tool_name "list_planned_routes"
      title "Planned routes"
      description <<~TEXT.squish
        The rider's planned routes, newest first. tags keeps only the routes carrying every tag given,
        ignoring case. Call get_planned_route for a route's waypoints, share url and path.
        #{PlannedRouteRepresentation::DESCRIPTION}
      TEXT
      annotations read_only_hint: true, idempotent_hint: true, open_world_hint: false

      input_schema(
        type: "object",
        properties: { tags: { type: "array", items: { type: "string" }, description: "Tags the routes must all carry." } },
        additionalProperties: false
      )

      output_schema(
        type: "object",
        properties: { planned_routes: { type: "array", items: PlannedRouteRepresentation::SUMMARY_SCHEMA } },
        required: %w[planned_routes],
        additionalProperties: false
      )

      def self.call(tags: [], server_context:)
        routes = Current.user.planned_routes.select(PlannedRoute.column_names - %w[path elevation_samples])
                            .tagged_with_all(tags).recent
        result(planned_routes: routes.map { PlannedRouteRepresentation.summary(it) })
      end
    end
  end
end
