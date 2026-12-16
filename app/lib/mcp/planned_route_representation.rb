# A planned route as the MCP tools return it: one row of list_planned_routes, and the whole of
# get_planned_route and of the write tools' answers. The stored coordinates and elevation samples
# only come out as the opt-in path.
module Mcp
  module PlannedRouteRepresentation
    DESCRIPTION = <<~TEXT.squish.freeze
      sport is one of #{PlannedRoute.sports.keys.join(", ")}.
      distance_m and elevation_gain_m are null until the route has been routed.
    TEXT

    SUMMARY_PROPERTIES = {
      id: { type: "integer" },
      name: { type: "string" },
      sport: { type: "string", enum: PlannedRoute.sports.keys },
      distance_m: { type: %w[number null] },
      elevation_gain_m: { type: %w[number null] },
      tags: { type: "array", items: { type: "string" } }
    }.freeze

    SUMMARY_SCHEMA = { type: "object", properties: SUMMARY_PROPERTIES, required: SUMMARY_PROPERTIES.keys.map(&:to_s),
                       additionalProperties: false }.freeze

    DETAIL_PROPERTIES = {
      **SUMMARY_PROPERTIES,
      visibility: { type: "string", enum: PlannedRoute.visibilities.keys },
      share_url: { type: %w[string null] },
      waypoints: { type: "array", items: { type: "array", items: { type: "number" }, minItems: 2, maxItems: 2 } }
    }.freeze

    DETAIL_SCHEMA = { type: "object", properties: { **DETAIL_PROPERTIES, path: Tool::PATH_SCHEMA },
                      required: DETAIL_PROPERTIES.keys.map(&:to_s), additionalProperties: false }.freeze

    SAVED_PROPERTIES = { **DETAIL_PROPERTIES, url: { type: "string" } }.freeze

    SAVED_SCHEMA = { type: "object", properties: SAVED_PROPERTIES, required: SAVED_PROPERTIES.keys.map(&:to_s),
                     additionalProperties: false }.freeze

    module_function

    def summary(route)
      {
        id: route.id,
        name: route.name,
        sport: route.sport,
        distance_m: route.distance_meters&.to_f,
        elevation_gain_m: route.elevation_gain_meters&.to_f,
        tags: route.tags
      }
    end

    def detail(route, path_detail: "none")
      object = {
        **summary(route),
        visibility: route.visibility,
        share_url: share_url(route),
        waypoints: route.waypoints
      }
      object[:path] = path(route, Tool::PATH_BUDGETS.fetch(path_detail)) if Tool::PATH_BUDGETS.key?(path_detail)
      object
    end

    # The write tools' answer: the detail without path, and the route's page in Selvan.
    def saved(route)
      { **detail(route), url: "#{Server.origin}#{Rails.application.routes.url_helpers.planned_route_path(route)}" }
    end

    def share_url(route)
      return unless route.shareable_link?

      token = route.signed_id(purpose: :share)
      "#{Server.origin}#{Rails.application.routes.url_helpers.shared_planned_route_path(token)}"
    end

    # BRouter's elevation samples line up one for one with the path's points.
    def path(route, max_points)
      samples = route.elevation_samples || []
      points = route.path_coordinates.each_with_index.map { |(lng, lat), index| [ lng, lat, samples.dig(index, 1)&.to_f ] }
      PathSimplifier.call(points, max_points:).presence
    end
  end
end
