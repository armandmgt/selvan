module Mcp
  module Tools
    class SearchPlaces < Mcp::Tool
      LIMIT = RiderLimit.new("search_places", to: 60, within: 10.minutes)

      tool_name "search_places"
      title "Search places"
      description <<~TEXT.squish
        Finds places by name (towns, peaks, passes, addresses…) and returns at most 5 matches with
        their [lng, lat] coordinates, best first. Pass near as [lng, lat] to prefer matches close to
        a point. An empty list means nothing matched. Limited to #{LIMIT.to} searches every
        #{LIMIT.within.in_minutes.to_i} minutes per rider.
      TEXT
      annotations read_only_hint: true, idempotent_hint: true, open_world_hint: true

      input_schema(
        properties: {
          query: { type: "string", minLength: 1, description: "The place to look for, e.g. \"Col du Galibier\"." },
          near: { type: "array", items: { type: "number" }, minItems: 2, maxItems: 2, description: "[lng, lat] to bias results toward." }
        },
        required: %w[query]
      )

      output_schema(
        type: "object",
        properties: {
          places: { type: "array", items: {
            type: "object",
            properties: {
              name: { type: "string" },
              kind: nullable(type: "string"),
              coordinates: { type: "array", items: { type: "number" }, minItems: 2, maxItems: 2 }
            },
            required: %w[name kind coordinates], additionalProperties: false
          } }
        },
        required: %w[places],
        additionalProperties: false
      )

      def self.call(query:, near: nil, server_context:)
        unless LIMIT.allow?(Current.user)
          return error(:rate_limited, "Rate limit exceeded: at most #{LIMIT.to} place searches every " \
                                      "#{LIMIT.within.in_minutes.to_i} minutes. Retry after #{LIMIT.seconds_until_reset} seconds.")
        end

        places = NominatimClient.new.forward_geocode(query, near: near)
        result(places: places.map(&:to_h))
      rescue NominatimClient::Error
        error(:geocoding_failed, "Place search is unavailable right now. Try again later.")
      end
    end
  end
end
