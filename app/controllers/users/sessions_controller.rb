class Users::SessionsController < ApplicationController
  def destroy
    Current.user.sessions.listed.where.not(id: Current.session).find(params[:id]).destroy

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace("profile-sessions", partial: "users/sessions/sessions",
                                                                       locals: { sessions: Current.user.sessions.listed })
      end
      format.html { redirect_to user_path, notice: "Accès révoqué." }
    end
  end
end
