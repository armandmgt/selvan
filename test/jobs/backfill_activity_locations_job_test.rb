require "test_helper"

class BackfillActivityLocationsJobTest < ActiveJob::TestCase
  setup do
    ActivityDataPoint.delete_all
    @stuck = activities(:one)
    @stuck.update!(location: "Unknown")
    add_point(@stuck)
    add_point(@stuck, at: 1)
  end

  test "enqueues one lookup per Unknown activity with a located point" do
    add_point(activities(:two))
    activities(:this_week_ride).update!(location: "Unknown")
    activities(:this_month_run).update!(location: "Unknown")
    activities(:this_month_run).activity_data_points.create!(recorded_at: Time.current)

    BackfillActivityLocationsJob.perform_now

    assert_equal [ @stuck ], enqueued_lookups
  end

  test "enqueues nothing for activities already located when run again" do
    stub_reverse_geocode
    perform_enqueued_jobs(only: LocateActivityJob) { BackfillActivityLocationsJob.perform_now }
    assert_equal "Paris", @stuck.reload.location

    assert_no_enqueued_jobs(only: LocateActivityJob) { BackfillActivityLocationsJob.perform_now }
  end

  test "the data migration enqueues the backfill" do
    require Rails.root.join("db/data/20261219150000_backfill_activity_locations")

    assert_enqueued_with(job: BackfillActivityLocationsJob) { BackfillActivityLocations.new.up }
  end

  private

  def enqueued_lookups
    enqueued_jobs.select { it["job_class"] == "LocateActivityJob" }
                 .map { GlobalID::Locator.locate(it["arguments"].first["_aj_globalid"]) }
  end

  def add_point(activity, at: 0)
    activity.activity_data_points.create!(recorded_at: activity.start_time + at, location: "SRID=4326;POINT(2.3522 48.8566)")
  end
end
