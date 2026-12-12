# The code /authorize hands back, redeemed once at /token for the Assistant connecté's first
# token pair. Nothing is stored (ADR 0011): the code is signed, carries what the token request
# must match, and is bound to the session's refresh_generation, which issuing the tokens bumps.
module Oauth
  class AuthorizationCode
    TTL = 1.minute

    class << self
      def issue(session, request)
        verifier.generate({ session_id: session.id, refresh_generation: session.refresh_generation,
                            client_id: request.client_id, redirect_uri: request.redirect_uri,
                            resource: request.resource, code_challenge: request.code_challenge },
                          expires_in: TTL, purpose: :oauth_authorization_code)
      end

      # The session and its first tokens.
      def redeem(code, client_id:, redirect_uri:, code_verifier:, resource:)
        grant = verifier.verified(code.to_s, purpose: :oauth_authorization_code)&.with_indifferent_access
        raise invalid_grant("The code is invalid or expired") unless grant
        raise invalid_grant("The code was issued to another client") unless grant[:client_id] == client_id
        raise invalid_grant("redirect_uri doesn't match the authorization request") unless grant[:redirect_uri] == redirect_uri
        raise Error.new(:invalid_target, "resource doesn't match the authorization request") if resource.present? && grant[:resource] != resource
        raise invalid_grant("code_verifier doesn't match the code_challenge") unless pkce_verified?(code_verifier, grant[:code_challenge])

        session = Session.assistant.find_by(id: grant[:session_id], refresh_generation: grant[:refresh_generation])
        tokens = session&.rotate_assistant_tokens!
        raise invalid_grant("The code was already used") unless tokens

        [ session, tokens ]
      end

      private
        def verifier
          Rails.application.message_verifier(:oauth_authorization_code)
        end

        def pkce_verified?(code_verifier, code_challenge)
          return false if code_verifier.blank?

          challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(code_verifier), padding: false)
          ActiveSupport::SecurityUtils.secure_compare(challenge, code_challenge.to_s)
        end

        def invalid_grant(description)
          Error.new(:invalid_grant, description)
        end
    end
  end
end
