# Builds the MCP server one request is served by (ADR 0012): only the tools the
# session's scopes allow, and the conventions every tool's output follows.
module Mcp
  class Server
    INSTRUCTIONS = <<~TEXT.squish.freeze
      Quantities are SI units, named by their key's suffix (distance_m, moving_time_s, avg_speed_mps, power_w, heart_rate_bpm).
      Timestamps are ISO 8601 with the Europe/Paris offset.
      Names the rider typed (activities, routes, gear) are returned verbatim, usually in French.
      New planned routes are private.
      When the rider names places, call search_places before create_planned_route.
      Share the url a tool returns so the rider can open it in Selvan.
    TEXT

    class << self
      attr_accessor :tools

      def build(scopes:)
        ::MCP::Server.new(name: "selvan", title: "Selvan", website_url: origin, icons: icons, instructions: INSTRUCTIONS,
                          tools: tools.select { scopes.include?(it.required_scope) })
      end

      def tool_named(name)
        tools.find { it.name_value == name }
      end

      def origin
        Rails.configuration.x.origin
      end

      def icons
        [ { src: "#{origin}/icon.svg", mime_type: "image/svg+xml", sizes: [ "any" ] },
          { src: "#{origin}/icon-512.png", mime_type: "image/png", sizes: [ "512x512" ] } ]
      end

      def resource
        "#{origin}/mcp"
      end

      def resource_metadata
        ::MCP::Server::OAuth::ProtectedResourceMetadata.new(
          resource: resource, authorization_servers: [ origin ], scopes_supported: AssistantSession::SCOPES
        )
      end
    end

    self.tools = [ Tools::GetAthlete, Tools::ListActivities, Tools::GetActivity, Tools::GetActivityStreams,
                   Tools::GetForme, Tools::ListGear, Tools::ListPlannedRoutes, Tools::GetPlannedRoute, Tools::SearchPlaces,
                   Tools::CreatePlannedRoute, Tools::UpdatePlannedRoute ]
  end
end
