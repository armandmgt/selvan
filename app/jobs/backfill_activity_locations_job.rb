# Enqueues a town lookup for every activity stuck on "Unknown" that has a
# located data point. Located activities drop out, so it is safe to run again.
class BackfillActivityLocationsJob < ApplicationJob
  queue_as :default

  def perform
    Activity.where(location: Activity::UNKNOWN_LOCATION)
            .where(id: ActivityDataPoint.where.not(location: nil).select(:activity_id))
            .in_batches do |activities|
      ActiveJob.perform_all_later(activities.select(:id).map { LocateActivityJob.new(it) })
    end
  end
end
