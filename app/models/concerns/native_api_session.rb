# The bearer a native app sends on JSON requests. It is signed for the same Session row as the
# webview cookie, so destroying the row (sign-out, password reset, account deletion) kills both
# credentials at once. Tokens don't expire in v1.
module NativeApiSession
  extend ActiveSupport::Concern

  included do
    # Bound to created_at, which never changes, so the token lasts the session's life.
    # Only browser sessions are accepted at lookup: the other kinds have their own purposes and routes.
    generates_token_for :native_api do
      created_at.to_i
    end
  end

  class_methods do
    def find_by_native_api_token(token)
      session = find_by_token_for(:native_api, token)
      session if session&.browser?
    end
  end
end
