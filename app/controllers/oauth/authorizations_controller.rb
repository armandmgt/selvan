# /authorize: the rider's consent, asked every time and never remembered. Allowing creates a
# new Assistant connecté and sends the assistant a code for it (ADR 0011).
class Oauth::AuthorizationsController < ApplicationController
  rate_limit to: 10, within: 3.minutes, with: -> { render_error "Trop de tentatives. Veuillez réessayer plus tard.", status: :too_many_requests }

  before_action :set_authorization_request

  def new
  end

  def create
    if params[:decision] == "allow"
      session = Current.user.sessions.create!(
        kind: :assistant, oauth_client_id: @client.client_id, client_name: @client.client_name,
        scopes: @authorization_request.granted_scopes(write_allowed: params[:planned_routes_write] == "1"),
        user_agent: request.user_agent, ip_address: request.remote_ip
      )
      redirect_back_to_client code: Oauth::AuthorizationCode.issue(session, @authorization_request)
    else
      redirect_back_to_client error: "access_denied"
    end
  end

  private
    def set_authorization_request
      @authorization_request = Oauth::AuthorizationRequest.new(params)
      @client = @authorization_request.client

      if (error = @authorization_request.error)
        redirect_back_to_client(**error.to_h)
      end
    rescue Oauth::ClientMetadata::Invalid
      render_error "Selvan n’a pas pu vérifier l’identité de cet assistant."
    rescue Oauth::AuthorizationRequest::InvalidRedirectUri
      render_error "Cet assistant n’a pas déclaré cette adresse de redirection."
    end

    def redirect_back_to_client(**params)
      redirect_to @authorization_request.redirect_uri_with(**params), allow_other_host: true
    end

    def render_error(message, status: :bad_request)
      render :error, status: status, locals: { message: message }
    end
end
