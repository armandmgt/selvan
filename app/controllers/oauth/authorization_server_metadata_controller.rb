# RFC 8414 metadata: where an assistant that found Selvan through /mcp's protected-resource
# metadata learns how to get a token. Clients identify by CIMD URL, never by registering.
class Oauth::AuthorizationServerMetadataController < ActionController::API
  def show
    origin = Mcp::Server.origin

    render json: {
      issuer: origin,
      authorization_endpoint: "#{origin}/authorize",
      token_endpoint: "#{origin}/token",
      revocation_endpoint: "#{origin}/revoke",
      response_types_supported: [ "code" ],
      grant_types_supported: %w[authorization_code refresh_token],
      code_challenge_methods_supported: [ "S256" ],
      token_endpoint_auth_methods_supported: [ "none" ],
      revocation_endpoint_auth_methods_supported: [ "none" ],
      scopes_supported: AssistantSession::SCOPES,
      client_id_metadata_document_supported: true,
      authorization_response_iss_parameter_supported: true
    }
  end
end
