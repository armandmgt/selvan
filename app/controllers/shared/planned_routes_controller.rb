class Shared::PlannedRoutesController < ApplicationController
  include LinkPreview

  allow_unauthenticated_access only: %i[show preview]
  layout "shared"

  rescue_from ActiveSupport::MessageVerifier::InvalidSignature, with: :not_found

  before_action :set_planned_route

  def show
    respond_to do |format|
      format.html
      format.gpx do
        send_data @planned_route.to_gpx,
                  filename: "#{@planned_route.name.parameterize.presence || 'route'}.gpx",
                  type: "application/gpx+xml"
      end
    end
  end

  private

  def set_planned_route
    @planned_route = PlannedRoute.find_signed!(params[:token], purpose: :share)
    not_found unless @planned_route.shareable_link?
  end

  def shared_record = @planned_route

  def not_found
    head :not_found
  end
end
