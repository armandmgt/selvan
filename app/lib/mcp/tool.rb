# What every Selvan MCP tool shares (ADR 0010, docs/mcp.md). Tools read through
# Current.user, which McpController sets from the assistant's session.
module Mcp
  class Tool < ::MCP::Tool
    TIME_ZONE = "Europe/Paris"
    PATH_BUDGETS = { "low" => 200, "high" => 1_000 }.freeze
    PATH_DETAIL_SCHEMA = { type: "string", enum: [ "none", *PATH_BUDGETS.keys ], default: "none" }.freeze
    # A path's points as [lng, lat, alt_m]; null when the record has no geometry.
    PATH_SCHEMA = {
      type: %w[array null],
      items: { type: "array", prefixItems: [ { type: "number" }, { type: "number" }, { type: %w[integer null] } ], minItems: 3, maxItems: 3 }
    }.freeze

    class << self
      # The OAuth scope a session needs for this tool to be listed or called.
      def required_scope(scope = nil)
        scope ? @required_scope = scope : (@required_scope || "read")
      end

      private
        # The object as structuredContent, and as one JSON text block for clients that only read content.
        def result(object)
          ::MCP::Tool::Response.new([ { type: "text", text: object.to_json } ], structured_content: object)
        end

        # `code` is one of the native JSON error codes; `message` is English, written for the model.
        def error(code, message, **details)
          object = { code: code.to_s, message: message, **details }
          ::MCP::Tool::Response.new([ { type: "text", text: object.to_json } ], structured_content: object, error: true)
        end

        def timestamp(time)
          time&.in_time_zone(TIME_ZONE)&.iso8601
        end

        # JSON Schema for a value that may be absent: `nullable(type: "integer")`.
        def nullable(type:, **schema)
          { type: [ *type, "null" ], **schema }
        end
    end
  end
end
