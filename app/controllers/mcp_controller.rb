# The MCP endpoint (ADR 0012): one stateless POST, one JSON response. The SDK's transport
# does the protocol and the bearer challenge; this controller resolves the Assistant
# connecté, rate-limits it, and copies the transport's response through.
class McpController < ActionController::API
  RATE_LIMIT = 120
  RATE_LIMIT_WINDOW = 1.minute

  before_action :resume_assistant_session
  rate_limit to: RATE_LIMIT, within: RATE_LIMIT_WINDOW, by: -> { Current.session.id }, if: -> { Current.session },
             with: :render_rate_limited

  def create
    status, headers, body = transport.handle_request(request)

    self.status = status
    response.headers.merge!(headers)
    self.response_body = body
  end

  private
    def token_verifier
      @token_verifier ||= Mcp::TokenVerifier.new
    end

    def bearer_token
      request.authorization.to_s[/\ABearer +(\S+)\z/i, 1]
    end

    def resume_assistant_session
      Current.session = token_verifier.session_for(bearer_token)
      record_session_use(Current.session) if Current.session
    end

    def record_session_use(session)
      return if session.last_used_at&.after?(Authentication::LAST_USED_GRANULARITY.ago)

      session.update_column(:last_used_at, Time.current)
    end

    def transport
      ::MCP::Server::Transports::StreamableHTTPTransport.new(
        Mcp::Server.build(scopes: Current.session&.scopes.to_a),
        stateless: true,
        enable_json_response: true,
        serve_subscriptions_listen: false,
        allowed_hosts: [ URI(Mcp::Server.origin).host ],
        allowed_origins: :any,
        token_verifier: token_verifier,
        resource_metadata: Mcp::Server.resource_metadata,
        required_scopes: require_scopes!
      )
    end

    # A tool the session's scopes leave out isn't listed, but a call naming it anyway is a 403
    # insufficient_scope step-up challenge rather than "tool not found".
    def require_scopes!
      return [] unless jsonrpc_request.is_a?(Hash) && jsonrpc_request["method"] == "tools/call"

      tool = Mcp::Server.tool_named(jsonrpc_request.dig("params", "name"))
      tool ? [ tool.required_scope ] : []
    end

    def jsonrpc_request
      return @jsonrpc_request if defined?(@jsonrpc_request)

      @jsonrpc_request = begin
        JSON.parse(request.raw_post.to_s)
      rescue JSON::ParserError
        nil
      end
    end

    def render_rate_limited
      response.headers["Retry-After"] = RATE_LIMIT_WINDOW.to_i.to_s
      render status: :too_many_requests, json: {
        jsonrpc: "2.0",
        id: jsonrpc_request.is_a?(Hash) ? jsonrpc_request["id"] : nil,
        error: { code: -32000, message: "Rate limit exceeded: at most #{RATE_LIMIT} calls a minute. Retry after #{RATE_LIMIT_WINDOW.to_i} seconds." }
      }
    end
end
