# /token for public clients (PKCE, no client secret): a code becomes the first token pair, and
# a refresh token rotates both (ADR 0011). Errors are RFC 6749 §5.2 JSON.
class Oauth::TokensController < ActionController::API
  before_action { response.cache_control[:no_store] = true }
  rate_limit to: 10, within: 3.minutes,
             with: -> { render_error Oauth::Error.new(:temporarily_unavailable, "Too many requests, retry later"), status: :too_many_requests }

  rescue_from(Oauth::Error) { render_error it }
  rescue_from(ActionController::ParameterMissing) { render_error Oauth::Error.new(:invalid_request, it.message) }

  def create
    case params[:grant_type]
    when "authorization_code" then exchange_code
    when "refresh_token" then refresh
    else raise Oauth::Error.new(:unsupported_grant_type, "Supported grant types: authorization_code, refresh_token")
    end
  end

  private
    def exchange_code
      code, redirect_uri, client_id, code_verifier = params.require(%i[code redirect_uri client_id code_verifier])
      session, tokens = Oauth::AuthorizationCode.redeem(code, client_id:, redirect_uri:, code_verifier:, resource: params[:resource])
      render_tokens session, tokens
    end

    def refresh
      refresh_token, client_id = params.require(%i[refresh_token client_id])
      check_resource

      session = Session.find_by_assistant_refresh_token(refresh_token)
      tokens = session&.rotate_assistant_tokens! if session&.oauth_client_id == client_id
      raise Oauth::Error.new(:invalid_grant, "The refresh token is invalid or was already used") unless tokens

      render_tokens session, tokens
    end

    def check_resource
      return if params[:resource].blank? || params[:resource] == Mcp::Server.resource

      raise Oauth::Error.new(:invalid_target, "resource must be #{Mcp::Server.resource}")
    end

    def render_tokens(session, tokens)
      render json: { **tokens, token_type: "Bearer", expires_in: AssistantSession::ACCESS_TOKEN_TTL.to_i,
                     scope: session.scopes.join(" ") }
    end

    def render_error(error, status: :bad_request)
      render json: error.to_h, status: status
    end
end
