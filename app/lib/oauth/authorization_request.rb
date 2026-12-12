# The parameters of one /authorize request, checked the same way on the consent page and when
# the rider answers it. Until the client and its redirect_uri check out there is nowhere safe
# to send an error, so `client` raises and the rider gets a page; every later problem is an
# `error` to redirect back with.
module Oauth
  class AuthorizationRequest
    PARAMS = %i[response_type client_id redirect_uri code_challenge code_challenge_method scope resource state].freeze
    WRITE_SCOPE = "planned_routes:write"

    class InvalidRedirectUri < StandardError; end

    attr_reader(*PARAMS)

    def initialize(params)
      params.slice(*PARAMS).each { |name, value| instance_variable_set(:"@#{name}", value.to_s.presence) }
    end

    def client
      @client ||= ClientMetadata.fetch(client_id).tap do |client|
        raise InvalidRedirectUri unless client.redirect_uri_allowed?(redirect_uri)
      end
    end

    def error
      if response_type != "code"
        Error.new(:unsupported_response_type, "Only response_type=code is supported")
      elsif code_challenge.blank? || code_challenge_method != "S256"
        Error.new(:invalid_request, "A code_challenge with code_challenge_method=S256 is required")
      elsif resource != Mcp::Server.resource
        Error.new(:invalid_target, "resource must be #{Mcp::Server.resource}")
      elsif (requested_scopes - AssistantSession::SCOPES).any?
        Error.new(:invalid_scope, "Supported scopes: #{AssistantSession::SCOPES.join(" ")}")
      end
    end

    # Reading is always granted; writing only when asked for and the rider leaves it ticked.
    def granted_scopes(write_allowed:)
      write_requested? && write_allowed ? [ "read", WRITE_SCOPE ] : [ "read" ]
    end

    def write_requested?
      requested_scopes.include?(WRITE_SCOPE)
    end

    def redirect_uri_host
      URI(redirect_uri).host
    end

    # RFC 9207: `iss` tells the client which server answered, against mix-up attacks.
    def redirect_uri_with(**params)
      uri = URI(redirect_uri)
      query = URI.decode_www_form(uri.query.to_s) + { **params, state: state, iss: Mcp::Server.origin }.compact.to_a
      uri.query = URI.encode_www_form(query)
      uri.to_s
    end

    def to_h
      PARAMS.index_with { public_send(it) }.compact
    end

    private
      def requested_scopes
        scope.to_s.split
      end
  end
end
