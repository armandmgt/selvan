require "test_helper"

class LocateActivityJobTest < ActiveJob::TestCase
  setup do
    @activity = activities(:one)
    @activity.activity_data_points.delete_all
    @activity.update!(location: "Unknown")
  end

  test "sets the town of the first located point in time" do
    add_point(lat: 45.0, lon: 6.0, at: 20)
    add_point(lat: nil, lon: nil, at: 0)
    add_point(lat: 48.4, lon: 2.7, at: 10)
    stub_reverse_geocode(place: "Fontainebleau")

    LocateActivityJob.perform_now(@activity)

    assert_equal "Fontainebleau", @activity.reload.location
    assert_requested :get, %r{/geocoding/2\.7,48\.4\.json}, times: 1
  end

  test "refreshes the rider's open pages once the town is known" do
    add_point
    stub_reverse_geocode

    assert_enqueued_with(job: Turbo::Streams::BroadcastStreamJob) do
      LocateActivityJob.perform_now(@activity)
      Turbo::StreamsChannel.refresh_debouncer_for([ @activity.user, :activities ]).wait
    end
  end

  test "leaves a location that is already set alone, without a lookup" do
    add_point
    @activity.update!(location: "Vincennes")
    geocoder = stub_reverse_geocode

    LocateActivityJob.perform_now(@activity)

    assert_equal "Vincennes", @activity.reload.location
    assert_not_requested geocoder
  end

  test "leaves a location set while the lookup was in flight alone" do
    add_point
    body = file_fixture("maptiler/reverse_geocode_town.json").read
    stub_request(:get, ReverseGeocodeHelper::MAPTILER_GEOCODING).to_return do
      Activity.find(@activity.id).update!(location: "Vincennes")
      { status: 200, body: body, headers: { "Content-Type" => "application/json" } }
    end

    LocateActivityJob.perform_now(@activity)

    assert_equal "Vincennes", @activity.reload.location
  end

  test "makes no lookup for an activity without located points" do
    add_point(lat: nil, lon: nil)
    geocoder = stub_reverse_geocode

    LocateActivityJob.perform_now(@activity)

    assert_equal "Unknown", @activity.reload.location
    assert_not_requested geocoder
  end

  test "ignores an activity deleted before the job runs" do
    geocoder = stub_reverse_geocode
    LocateActivityJob.perform_later(@activity)
    @activity.destroy!

    assert_nothing_raised { perform_enqueued_jobs(only: LocateActivityJob) }
    assert_not_requested geocoder
  end

  test "retries an unsuccessful response a few times, then leaves the activity Unknown" do
    add_point
    geocoder = stub_maptiler_geocoding(body: "{}", status: 503)

    assert_nothing_raised do
      perform_enqueued_jobs(only: LocateActivityJob) { LocateActivityJob.perform_later(@activity) }
    end

    assert_equal "Unknown", @activity.reload.location
    assert_requested geocoder, times: LocateActivityJob::ATTEMPTS
  end

  test "a retry after a timeout finds the town" do
    add_point
    body = file_fixture("maptiler/reverse_geocode_town.json").read
    stub_request(:get, ReverseGeocodeHelper::MAPTILER_GEOCODING)
      .to_timeout.then
      .to_return(status: 200, body: body, headers: { "Content-Type" => "application/json" })

    perform_enqueued_jobs(only: LocateActivityJob) { LocateActivityJob.perform_later(@activity) }

    assert_equal "Paris", @activity.reload.location
  end

  test "does not retry when MapTiler knows no place there" do
    add_point
    geocoder = stub_maptiler_geocoding(body: { features: [] }.to_json)

    perform_enqueued_jobs(only: LocateActivityJob) { LocateActivityJob.perform_later(@activity) }

    assert_equal "Unknown", @activity.reload.location
    assert_requested geocoder, times: 1
  end

  test "every lookup shares one concurrency slot" do
    jobs = [ activities(:one), activities(:two) ].map { LocateActivityJob.new(it) }

    assert jobs.all?(&:concurrency_limited?)
    assert_equal 1, jobs.map(&:concurrency_key).uniq.size
    assert_equal 1, LocateActivityJob.concurrency_limit
  end

  private

  def add_point(lat: 48.8566, lon: 2.3522, at: 0)
    @activity.activity_data_points.create!(recorded_at: @activity.start_time + at,
                                           location: ("SRID=4326;POINT(#{lon} #{lat})" if lat))
  end
end
