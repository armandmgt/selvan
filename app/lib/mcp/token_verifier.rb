# Resolves an MCP bearer to its Assistant connecté (ADR 0011). The transport verifies through
# it and McpController sets Current.session from the same lookup, so a request costs one query.
module Mcp
  class TokenVerifier
    def initialize
      @sessions = {}
    end

    # Native and service-account bearers are signed for other purposes, so they resolve to nil.
    def session_for(token)
      return if token.blank?

      @sessions.fetch(token) { @sessions[token] = Session.find_by_assistant_access_token(token) }
    end

    def verify(token)
      session = session_for(token)
      raise ::MCP::Server::OAuth::InvalidTokenError, "The access token is invalid or expired" unless session

      ::MCP::Server::OAuth::AccessToken.new(token: token, client_id: session.oauth_client_id, scopes: session.scopes,
                                            subject: session.user_id.to_s)
    end
  end
end
