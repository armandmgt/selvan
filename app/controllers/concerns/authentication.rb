module Authentication
  extend ActiveSupport::Concern

  LAST_USED_GRANULARITY = 1.hour

  included do
    before_action :require_authentication
    helper_method :authenticated?

    # Bearer auth is never ambient (the client attaches it deliberately), so a request
    # authenticated by a *resolved* native token needs no CSRF token. A bare Authorization
    # header does not count: otherwise any bearer-shaped string would exempt a cookie write.
    skip_forgery_protection if: -> { find_session_by_bearer.present? }
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private
    def authenticated?
      resume_session
    end

    def require_authentication
      resume_session || request_authentication
    end

    def resume_session
      Current.session ||= find_session&.tap { |session| record_session_use(session) }
    end

    # JSON requests carrying a bearer are bearer-only: a bad one is a 401, never a cookie
    # fallback. Everything else (HTML, or JSON without a bearer) is cookie-only.
    def find_session
      bearer_presented? ? find_session_by_bearer : find_session_by_cookie
    end

    def record_session_use(session)
      return if session.last_used_at&.after?(LAST_USED_GRANULARITY.ago)

      session.update_column(:last_used_at, Time.current)
    end

    def bearer_presented?
      request.format.json? && request.authorization.to_s.match?(/\ABearer /i)
    end

    # The `:native_api` bearer, on JSON requests only.
    def find_session_by_bearer
      return unless request.format.json?
      return @bearer_session if defined?(@bearer_session)

      @bearer_session = authenticate_with_http_token { |token, _options| Session.find_by_native_api_token(token) }
    end

    def authenticated_by_bearer?
      Current.session.present? && Current.session == find_session_by_bearer
    end

    def find_session_by_cookie
      Session.find_by(id: cookies.signed[:session_id]) if cookies.signed[:session_id]
    end

    def request_authentication
      return render_json_unauthenticated if request.format.json?

      session[:return_to_after_authenticating] = request.url
      redirect_to new_session_path
    end

    def render_json_unauthenticated
      response.headers["WWW-Authenticate"] = "Bearer"
      render_json_error :unauthenticated, status: :unauthorized
    end

    def after_authentication_url
      session.delete(:return_to_after_authenticating) || root_url
    end

    def start_new_session_for(user)
      user.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |session|
        Current.session = session
        cookies.signed.permanent[:session_id] = { value: session.id, httponly: true, same_site: :lax }
      end
    end

    def terminate_session
      Current.session.destroy
      cookies.delete(:session_id)
    end
end
