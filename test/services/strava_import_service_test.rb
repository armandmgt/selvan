require "test_helper"

class StravaImportServiceTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:one)
    @existing_ids = @user.activities.ids
    @zip_path = Rails.root.join("test/fixtures/files/exports/strava_one_activity.zip")
  end

  teardown do
    Array(@gear_zips).each { |path| File.delete(path) if File.exist?(path) }
  end

  test "imports activity with name from activities.csv" do
    call_service
    assert @user.activities.exists?(name: "Récup"), "Expected activity named 'Récup' to be imported"
  end

  test "maps Ride sport type to bike" do
    call_service
    assert @user.activities.exists?(name: "Récup", sport: "bike")
  end

  test "does not flag activity as name_pending when the CSV provides a name" do
    call_service
    refute @user.activities.find_by!(name: "Récup").name_pending
  end

  test "flags activity as name_pending when the CSV name is blank" do
    result = call_service(blank_name_zip_path)
    assert_equal 1, result[:imported]
    activity = @user.activities.find_by!(name: "Sortie importée")
    assert activity.name_pending, "expected the auto-named activity to await a real name"
  ensure
    File.delete(blank_name_zip_path) if File.exist?(blank_name_zip_path)
  end

  test "returns imported count" do
    result = call_service
    assert_equal 1, result[:imported]
    assert_equal 0, result[:skipped]
    assert_equal 0, result[:failed]
  end

  test "skips duplicate on second import" do
    call_service
    result = call_service
    assert_equal 0, result[:imported]
    assert_equal 1, result[:skipped]
  end

  test "updates activity name on re-import" do
    call_service
    activity = @user.activities.find_by!(name: "Récup")
    activity.update!(name: "Changed")

    call_service

    assert_equal "Récup", activity.reload.name
  end

  test "imports a GPX activity with name and sport from activities.csv" do
    result = call_service(gpx_zip_path)
    assert_equal 1, result[:imported]
    activity = @user.activities.find_by!(name: "Sortie GPX")
    assert_equal "bike", activity.sport
    assert_operator activity.distance.to_f, :>, 0
    assert_equal 5, activity.activity_data_points.count
  end

  test "dedups GPX activity on re-import" do
    call_service(gpx_zip_path)
    result = call_service(gpx_zip_path)
    assert_equal 0, result[:imported]
    assert_equal 1, result[:skipped]
  end

  test "retains the FIT source file so the activity can be re-imported" do
    call_service
    activity = @user.activities.find_by!(name: "Récup")
    assert activity.source_file.attached?, "expected the source file to be retained"
    assert activity.source_file.filename.to_s.downcase.end_with?(".fit")
  end

  test "retains the GPX source file so the activity can be re-imported" do
    call_service(gpx_zip_path)
    activity = @user.activities.find_by!(name: "Sortie GPX")
    assert activity.source_file.attached?, "expected the source file to be retained"
    assert activity.source_file.filename.to_s.downcase.end_with?(".gpx")
  end

  test "creates the gear an activities.csv names and assigns it" do
    result = call_service(gear_zip_path([ [ "Ride", "Tarmac SL7" ], [ "Run", "Pegasus 40" ] ]))

    assert_equal 2, result[:imported]
    bike = @user.gears.find_by!(name: "Tarmac SL7")
    shoes = @user.gears.find_by!(name: "Pegasus 40")
    assert_equal [ "bike", "shoes" ], [ bike.kind, shoes.kind ]
    assert_equal [ bike ], bike.activities.to_a.map(&:gear)
    assert_equal "run", shoes.activities.sole.sport
  end

  test "assigns existing gear of the same name, retired gear included" do
    retired = gears(:retired_bike)

    assert_no_difference("Gear.count") { call_service(gear_zip_path([ [ "Ride", retired.name ] ])) }

    assert_equal 1, retired.activities.count
  end

  test "names the same gear once across many activities" do
    assert_difference("Gear.count", 1) do
      call_service(gear_zip_path([ [ "Ride", "Tarmac SL7" ], [ "Gravel Ride", "Tarmac SL7" ] ]))
    end
  end

  test "leaves gear named on a sport without gear unassigned" do
    assert_no_difference("Gear.count") { call_service(gear_zip_path([ [ "Swim", "Bonnet" ] ])) }

    assert_nil @user.activities.find_by!(sport: "swim").gear
  end

  test "an activity with a blank gear cell gets its sport's default" do
    gears(:road_bike).update!(default_sports: %w[bike])

    call_service(gear_zip_path([ [ "Ride", "" ] ]))

    assert_equal gears(:road_bike), @user.activities.find_by!(name: "Activité 1").gear
  end

  test "an archive without a gear column imports as before, with the sport's default" do
    gears(:road_bike).update!(default_sports: %w[bike])

    assert_no_difference("Gear.count") do
      result = call_service
      assert_equal 1, result[:imported]
    end

    assert_equal gears(:road_bike), @user.activities.find_by!(name: "Récup").gear
  end

  test "re-importing an archive that names gear assigns it to the already imported activity" do
    call_service(gear_zip_path([ [ "Ride", "" ] ]))
    activity = @user.activities.find_by!(name: "Activité 1")
    assert_nil activity.gear

    result = call_service(gear_zip_path([ [ "Ride", "Tarmac SL7" ] ]))

    assert_equal 1, result[:skipped]
    assert_equal "Tarmac SL7", activity.reload.gear.name
  end

  test "each imported activity is located by its own job, not during the import" do
    path = gear_zip_path([ [ "Ride", "" ], [ "Run", "" ] ])

    assert_enqueued_jobs(2, only: LocateActivityJob) { call_service(path) }

    imported = @user.activities.where(name: [ "Activité 1", "Activité 2" ])
    assert_equal [ "Unknown", "Unknown" ], imported.pluck(:location)
    imported.each { |activity| assert_enqueued_with(job: LocateActivityJob, args: [ activity ]) }
    assert_not_requested :get, ReverseGeocodeHelper::MAPTILER_GEOCODING
  end

  test "a skipped duplicate enqueues no lookup" do
    call_service

    assert_no_enqueued_jobs(only: LocateActivityJob) { assert_equal 1, call_service[:skipped] }
  end

  test "an activity that fails to import enqueues no lookup" do
    path = Rails.root.join("tmp/strava_broken_#{SecureRandom.hex(4)}.zip")
    @gear_zips = [ path ]
    Zip::File.open(path.to_s, create: true) do |zip|
      zip.get_output_stream("activities/1.fit.gz") { |io| io.write("not gzipped") }
    end

    assert_no_enqueued_jobs(only: LocateActivityJob) { assert_equal 1, call_service(path.to_s)[:failed] }
  end

  test "a gzipped activity that expands past the cap fails without stopping the import" do
    padded = gpx_starting_at(Time.utc(2026, 6, 1, 8)) + " " * 200.kilobytes
    path = zip_path(
      "activities/1.gpx.gz" => ActiveSupport::Gzip.compress(padded),
      "activities/2.gpx" => gpx_starting_at(Time.utc(2026, 6, 2, 8))
    )
    assert_operator File.size(path), :<, 10.kilobytes

    result = with_cap(:MAX_ACTIVITY_BYTES, 100.kilobytes) { call_service(path) }

    assert_equal [ 1, 1 ], result.values_at(:imported, :failed)
    assert_equal [ { file: "activities/1.gpx.gz",
                     error: "Fichier trop volumineux une fois décompressé (100 ko maximum)." } ], result[:errors]
    assert_equal [ Time.utc(2026, 6, 2, 8) ], imported_start_times
  end

  test "an uncompressed activity past the cap fails too" do
    path = zip_path("activities/1.gpx" => gpx_starting_at(Time.utc(2026, 6, 1, 8)) + " " * 200.kilobytes)

    result = with_cap(:MAX_ACTIVITY_BYTES, 100.kilobytes) { call_service(path) }

    assert_equal [ 0, 1 ], result.values_at(:imported, :failed)
  end

  test "a gzip header that never ends is capped before it yields any output" do
    header = [ 0x1f, 0x8b, 8, 0x08, 0, 0, 3 ].pack("CCCCVCC")
    path = zip_path("activities/1.gpx.gz" => header + "a" * 200.kilobytes)

    result = with_cap(:MAX_ACTIVITY_BYTES, 100.kilobytes) { call_service(path) }

    assert_equal "Fichier trop volumineux une fois décompressé (100 ko maximum).", result[:errors].sole[:error]
  end

  test "an oversized activity leaves no temporary file behind" do
    path = zip_path("activities/1.gpx" => " " * 200.kilobytes)

    upload = Rack::Test::UploadedFile.new(path, "application/zip")
    original = ENV["TMPDIR"]
    Dir.mktmpdir do |dir|
      ENV["TMPDIR"] = dir
      with_cap(:MAX_ACTIVITY_BYTES, 100.kilobytes) do
        assert_equal 1, StravaImportService.new(@user, upload).call[:failed]
      end
      assert_empty Dir.children(dir)
    ensure
      ENV["TMPDIR"] = original
    end
  end

  test "an activities.csv past the cap fails the import before any activity" do
    path = gear_zip_path([ [ "Ride", "Tarmac SL7" ] ])

    assert_no_difference([ "Activity.count", "Gear.count" ]) do
      error = assert_raises(StravaImportService::LimitExceeded) do
        with_cap(:MAX_CSV_BYTES, 50) { call_service(path) }
      end
      assert_equal "Le fichier activities.csv de cette archive est trop volumineux (50 octets maximum).", error.message
    end
  end

  test "passing the total cap stops the import and keeps what was already imported" do
    gpx = 4.times.map { |i| gpx_starting_at(Time.utc(2026, 6, 1 + i, 8)) }
    path = zip_path(gpx.each_with_index.to_h { |content, i| [ "activities/#{i + 1}.gpx", content ] })

    result = with_cap(:MAX_TOTAL_BYTES, gpx.first(2).sum(&:bytesize) + 1) { call_service(path) }

    assert_equal [ 2, 1 ], result.values_at(:imported, :failed)
    assert_equal "activities/3.gpx", result[:errors].sole[:file]
    assert_match(/\AImport interrompu/, result[:errors].sole[:error])
    assert_equal [ Time.utc(2026, 6, 1, 8), Time.utc(2026, 6, 2, 8) ], imported_start_times
  end

  test "files the import ignores don't count towards the total cap" do
    gpx = gpx_starting_at(Time.utc(2026, 6, 1, 8))
    path = zip_path("activities/1.gpx" => gpx, "media/1.jpg" => "x" * 200.kilobytes)

    result = with_cap(:MAX_TOTAL_BYTES, gpx.bytesize) { call_service(path) }

    assert_equal [ 1, 0 ], result.values_at(:imported, :failed)
  end

  test "an archive with too many entries is refused" do
    path = zip_path("activities/1.gpx" => gpx_starting_at(Time.utc(2026, 6, 1, 8)), "media/1.jpg" => "x")

    with_cap(:MAX_ENTRIES, 2) { assert_equal 1, call_service(path)[:imported] }

    error = assert_raises(StravaImportService::LimitExceeded) do
      with_cap(:MAX_ENTRIES, 1) { call_service(path) }
    end
    assert_equal "Cette archive contient trop de fichiers (1 maximum).", error.message
  end

  private

  def with_cap(name, value, &) = stub_const(StravaImportService, name, value, &)

  def imported_start_times
    @user.activities.where.not(id: @existing_ids).order(:start_time).pluck(:start_time)
  end

  def zip_path(files)
    path = Rails.root.join("tmp/strava_caps_#{SecureRandom.hex(4)}.zip").to_s
    @gear_zips = [ *@gear_zips, path ]
    Zip::File.open(path, create: true) do |zip|
      files.each { |name, content| zip.get_output_stream(name) { |io| io.write(content) } }
    end
    path
  end

  # One GPX activity per [Strava type, gear name] row, a day apart so none
  # dedupes against another.
  def gear_zip_path(rows)
    path = Rails.root.join("tmp/strava_gear_#{SecureRandom.hex(4)}.zip")
    Zip::File.open(path.to_s, create: true) do |zip|
      zip.get_output_stream("activities.csv") do |io|
        io.write("Activity ID,Activity Name,Activity Type,Activity Gear,Filename\n")
        rows.each.with_index(1) do |(type, gear), index|
          io.write(%(#{index},Activité #{index},#{type},"#{gear}",activities/#{index}.gpx\n))
        end
      end
      rows.each_index do |index|
        zip.get_output_stream("activities/#{index + 1}.gpx") { |io| io.write(gpx_starting_at(Time.utc(2026, 6, 1, 8) - index.days)) }
      end
    end
    @gear_zips = [ *@gear_zips, path ]
    path.to_s
  end

  def gpx_starting_at(time)
    points = 3.times.map do |i|
      %(<trkpt lat="#{48.85 + i * 0.001}" lon="2.35"><time>#{(time + i * 10).utc.iso8601}</time></trkpt>)
    end
    %(<?xml version="1.0"?><gpx><trk><trkseg>#{points.join}</trkseg></trk></gpx>)
  end

  def gpx_zip_path
    Rails.root.join("test/fixtures/files/exports/strava_gpx_activity.zip")
  end

  # Builds a Strava-style export whose activities.csv has a blank "Activity Name",
  # so the import falls back to "Sortie importée" and should be flagged pending.
  def blank_name_zip_path
    @blank_name_zip_path ||= begin
      path = Rails.root.join("tmp/strava_blank_name_#{SecureRandom.hex(4)}.zip")
      fit_bytes = File.binread(Rails.root.join("test/fixtures/files/fit/bike.fit"))
      Zip::File.open(path.to_s, create: true) do |zip|
        zip.get_output_stream("activities/blank.fit") { |io| io.write(fit_bytes) }
        zip.get_output_stream("activities.csv") do |io|
          io.write("Activity ID,Activity Name,Activity Type,Filename\n")
          io.write("1,,Ride,activities/blank.fit\n")
        end
      end
      path.to_s
    end
  end

  def call_service(path = @zip_path)
    file = Rack::Test::UploadedFile.new(path, "application/zip")
    StravaImportService.new(@user, file).call
  end
end
