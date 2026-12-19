class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, only: :show, name: "exchange", with: -> { render_json_error :rate_limited, status: :too_many_requests }
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: "Veuillez réessayer plus tard." }

  # Cookie → token exchange for the native apps: the webview signs in, then the shell trades its
  # cookie for a bearer signed for the same Session row. A bearer can't mint another bearer.
  def show
    return render_json_error(:forbidden, status: :forbidden) if bearer_presented?

    response.cache_control[:no_store] = true
    respond_to do |format|
      format.json do
        # Predates the Jbuilder rule (docs/native-json-api.md).
        render json: { # rubocop:disable Selvan/RenderJsonBody
          token: Current.session.generate_token_for(:native_api),
          user: { id: Current.user.id, email_address: Current.user.email_address }
        }
      end
    end
  end

  def new
    redirect_to after_authentication_url if find_session_by_cookie.present?
  end

  def create
    if (user = User.authenticate_by(params.expect(user: [ :email_address, :password ])))
      if user.email_verified?
        start_new_session_for user
        redirect_to after_authentication_url
      else
        EmailVerificationsMailer.verify(user).deliver_later
        redirect_to new_session_path, alert: "Confirmez votre adresse email avant de vous connecter. Un nouveau lien de confirmation vient de vous être envoyé."
      end
    else
      redirect_to new_session_path, alert: "Adresse email ou mot de passe incorrect."
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other
  end
end
