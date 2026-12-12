# RFC 7009: either token of an Assistant connecté revokes it by destroying its session. Any
# token, valid or not, gets a 200, so the endpoint can't be used to test tokens.
class Oauth::RevocationsController < ActionController::API
  rate_limit to: 10, within: 3.minutes,
             with: -> { render json: { error: "temporarily_unavailable" }, status: :too_many_requests }

  def create
    token = params[:token].to_s
    session = Session.find_by_assistant_refresh_token(token) || Session.find_by_assistant_access_token(token)
    session.destroy if session && (params[:client_id].blank? || session.oauth_client_id == params[:client_id])

    head :ok
  end
end
