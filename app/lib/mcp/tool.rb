# What every Velo MCP tool shares (ADR 0010, docs/mcp.md). Tools read through
# Current.user, which McpController sets from the assistant's session.
module Mcp
  class Tool < ::MCP::Tool
    TIME_ZONE = "Europe/Paris"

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
        def error(code, message)
          object = { code: code.to_s, message: message }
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
