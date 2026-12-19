# Conventions every native JSON endpoint shares (ADR 0008, docs/native-json-api.md).
module JsonApi
  extend ActiveSupport::Concern

  class JsonRedirectError < StandardError; end

  included do
    # Before authentication, so an outdated build is told to update rather than
    # to sign in again.
    prepend_before_action :reject_outdated_native_build, if: -> { request.format.json? }
    after_action :guard_json_redirect, if: -> { request.format.json? }

    # A forgotten `format.json` branch fails CI; production only logs it.
    class_attribute :raise_on_json_redirect, default: Rails.env.local?

    rescue_from ActiveRecord::RecordNotFound, with: :render_json_not_found
  end

  private
    # `{ "error": { "code", "message", "fields"? } }`. The app branches on `code`;
    # `message` is French and ready to show, looked up from `api.errors.<code>`.
    def render_json_error(code, status:, fields: nil, message: I18n.t(code, scope: "api.errors"))
      error = { code: code.to_s, message: message }
      error[:fields] = fields if fields
      render json: { error: error }, status: status # rubocop:disable Selvan/RenderJsonBody -- the error envelope itself
    end

    # 422 `validation_failed`, with `fields` mapping each attribute to its error
    # keys (`{ "name": ["blank"] }`).
    def render_json_validation_failed(record)
      fields = record.errors.details.to_h { |attribute, details| [ attribute, details.map { it[:error].to_s } ] }
      render_json_error :validation_failed, status: :unprocessable_content, fields: fields
    end

    # Covers another user's record too: lookups go through `Current.user`, so it
    # isn't found either.
    def render_json_not_found(exception)
      raise exception unless request.format.json?
      render_json_error :not_found, status: :not_found
    end

    def native_client
      return @native_client if defined?(@native_client)
      @native_client = NativeClient.from_user_agent(request.user_agent)
    end

    def reject_outdated_native_build
      render_json_error :upgrade_required, status: :upgrade_required if native_client&.outdated?
    end

    def guard_json_redirect
      return unless response.redirect?

      message = "JSON response redirected: #{request.method} #{request.fullpath} → #{response.location}. " \
                "Give the action an explicit format.json branch."
      raise JsonRedirectError, message if raise_on_json_redirect
      logger.error(message)
    end
end
