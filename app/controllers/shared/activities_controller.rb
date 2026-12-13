class Shared::ActivitiesController < ApplicationController
  include LinkPreview

  allow_unauthenticated_access only: %i[show preview]
  layout "shared"

  rescue_from ActiveSupport::MessageVerifier::InvalidSignature, with: :not_found

  before_action :set_activity

  def show
  end

  private

  def set_activity
    @activity = Activity.find_signed!(params[:token], purpose: :share)
    not_found unless @activity.shareable_link?
  end

  def shared_record = @activity

  def not_found
    head :not_found
  end
end
