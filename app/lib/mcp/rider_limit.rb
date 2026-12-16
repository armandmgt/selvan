# A cap on one MCP tool's calls per rider, shared by all their Assistants connectés, for tools
# that cost Selvan an upstream request. The per-session limit in McpController covers the rest.
module Mcp
  class RiderLimit
    attr_reader :to, :within

    def initialize(name, to:, within:)
      @name, @to, @within = name, to, within
    end

    # Counts the call; false once the rider is past the limit for the current window.
    def allow?(user)
      count = Rails.cache.increment(key(user), 1, expires_in: within)
      count.nil? || count <= to
    end

    def seconds_until_reset
      (within - (Time.current.to_i % within)).to_i
    end

    private
      def key(user)
        "mcp/rider_limit/#{@name}/#{user.id}/#{Time.current.to_i / within.to_i}"
      end
  end
end
