# A new private planned route seeded from an activity's recorded path. The
# simplified track is re-routed through BRouter, so the saved path can differ
# from the one ridden.
class Activities::PlannedRoutesController < ApplicationController
  def create
    @activity = Current.user.activities.find(params[:activity_id])
    unless @activity.plannable_route?
      return redirect_to @activity, alert: t("planned_route.errors.activity_not_plannable")
    end

    planned_route = Current.user.planned_routes.new(
      name: t("planned_route.form.copy_suffix", name: @activity.name),
      sport: @activity.sport,
      waypoints: PlannedRoute.seed_waypoints(@activity.path_coordinates)
    )
    planned_route.route!
    planned_route.save!

    redirect_to planned_route, notice: t("planned_route.flash.created_from_activity")
  rescue BRouterClient::NoRouteFound
    redirect_to @activity, alert: t("planned_route.errors.no_route")
  rescue BRouterClient::Error => e
    Rails.logger.warn("BRouter failed: #{e.message}")
    redirect_to @activity, alert: t("planned_route.errors.routing_failed")
  end
end
