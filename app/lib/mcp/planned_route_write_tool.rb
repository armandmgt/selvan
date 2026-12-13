# What create_planned_route and update_planned_route share: their inputs, and saving through the
# same validations and BRouter routing as PlannedRoutesController.
module Mcp
  class PlannedRouteWriteTool < Tool
    ROUTING_LIMIT = RiderLimit.new("planned_route_routing", to: 40, within: 10.minutes)

    NAME_SCHEMA = { type: "string", description: "The route's name, as the rider would type it." }.freeze
    SPORT_SCHEMA = {
      type: "string", enum: PlannedRoute.sports.keys,
      description: "Picks the BRouter routing profile: road bike, gravel, MTB, e-bike, or on foot."
    }.freeze
    WAYPOINTS_SCHEMA = {
      type: "array", minItems: 2, maxItems: PlannedRoute::MAX_WAYPOINTS,
      items: { type: "array", items: { type: "number" }, minItems: 2, maxItems: 2 },
      description: "[lng, lat] pairs the route goes through, in order: the full list, replacing any previous one. " \
                   "Never place names: call search_places for their coordinates first."
    }.freeze
    TAGS_SCHEMA = {
      type: "array", items: { type: "string" },
      description: "The route's whole tag set (at most #{PlannedRoute::MAX_TAGS}, #{PlannedRoute::MAX_TAG_LENGTH} " \
                   "characters each). An empty list removes every tag."
    }.freeze

    class << self
      private
        # Validates, routes through BRouter when the route needs it, then saves; nothing is saved on an error.
        def save_routed(route)
          return validation_failed(route) if route.invalid?

          if route.needs_routing?
            return rate_limited unless ROUTING_LIMIT.allow?(Current.user)

            route.route!
          end

          route.save ? result(PlannedRouteRepresentation.saved(route)) : validation_failed(route)
        rescue BRouterClient::NoRouteFound
          error(:no_route, "BRouter found no route through these waypoints for #{route.sport}: one is probably off " \
                           "the network for this sport. Move it onto a road or path, or try another sport.")
        rescue BRouterClient::Error => e
          Rails.logger.warn("BRouter failed: #{e.message}")
          error(:routing_failed, "Routing is unavailable right now. Try again later.")
        end

        def validation_failed(route)
          fields = route.errors.details.to_h { |attribute, details| [ attribute, details.map { it[:error].to_s } ] }
          error(:validation_failed, "The route is invalid: #{route.errors.full_messages.to_sentence}.", fields:)
        end

        def rate_limited
          error(:rate_limited, "Rate limit exceeded: at most #{ROUTING_LIMIT.to} routings every " \
                               "#{ROUTING_LIMIT.within.in_minutes.to_i} minutes. Retry after #{ROUTING_LIMIT.seconds_until_reset} seconds.")
        end
    end
  end
end
