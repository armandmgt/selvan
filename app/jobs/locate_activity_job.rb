# Finds the town of an imported activity from its first located data point.
# Only ever replaces "Unknown", so it is safe to run again. Lookups run one at a
# time: a Strava archive can enqueue thousands at once.
class LocateActivityJob < ApplicationJob
  ATTEMPTS = 4

  queue_as :default
  limits_concurrency to: 1, key: "maptiler"
  discard_on ActiveJob::DeserializationError

  retry_on NominatimClient::Error, wait: :polynomially_longer, attempts: ATTEMPTS do |job, error|
    Rails.logger.warn "Activity #{job.arguments.first.id} stays unlocated: #{error.message}"
  end

  def perform(activity)
    return unless activity.location == Activity::UNKNOWN_LOCATION

    point = activity.activity_data_points.where.not(location: nil).order(:recorded_at, :id).first
    return unless point

    town = NominatimClient.new.reverse_geocode(point.location.y, point.location.x)
    store(activity, town) if town
  end

  private

  # Conditional in SQL, so a location set during the lookup wins.
  def store(activity, town)
    located = Activity.where(id: activity.id, location: Activity::UNKNOWN_LOCATION)
                      .update_all(location: town, updated_at: Time.current)
    activity.broadcast_activity_refresh if located.positive?
  end
end
