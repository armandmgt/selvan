# An Assistant connecté's OAuth credentials (ADR 0011). Both tokens are signed, never stored,
# and bound to refresh_generation: a rotation bumps it, which kills the outstanding pair.
# Revoke by destroying the session.
module AssistantSession
  extend ActiveSupport::Concern

  SCOPES = %w[read planned_routes:write].freeze
  ACCESS_TOKEN_TTL = 1.hour

  included do
    validate :scopes_are_known, if: :assistant?

    generates_token_for :assistant_access, expires_in: ACCESS_TOKEN_TTL do
      [ created_at.to_i, refresh_generation ]
    end

    generates_token_for :assistant_refresh do
      [ created_at.to_i, refresh_generation ]
    end
  end

  class_methods do
    def find_by_assistant_access_token(token)
      session = find_by_token_for(:assistant_access, token)
      session if session&.assistant?
    end

    def find_by_assistant_refresh_token(token)
      session = find_by_token_for(:assistant_refresh, token)
      session if session&.assistant?
    end
  end

  def assistant_tokens
    { access_token: generate_token_for(:assistant_access), refresh_token: generate_token_for(:assistant_refresh) }
  end

  # Nil when a concurrent rotation of the same refresh token got there first.
  def rotate_assistant_tokens!
    rotated = self.class.where(id:, refresh_generation:).update_all("refresh_generation = refresh_generation + 1")
    return if rotated.zero?

    self.refresh_generation += 1
    clear_attribute_change(:refresh_generation)
    assistant_tokens
  end

  private
    def scopes_are_known
      errors.add(:scopes, :inclusion) unless (scopes - SCOPES).empty?
    end
end
