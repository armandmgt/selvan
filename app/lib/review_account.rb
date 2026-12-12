# Fills one account with realistic data so every v1 screen has content for the
# App Store / Play reviewers and for store screenshots. Driven by
# `review_account:seed` (lib/tasks/review_account.rake).
#
# Idempotent: every seeded record has a stable identity (an activity's
# `recording_uuid`, a route / bike / component's name), so a re-run leaves one
# copy. It is also deliberately narrow: it only ever writes to the account named
# by `email`, refuses the smoke account, and refuses an account that holds data
# it did not seed.
class ReviewAccount
  class Refused < StandardError; end

  Result = Struct.new(:user, :password, :created, keyword_init: true) do
    alias_method :created?, :created
  end

  SEED_DIR = Rails.root.join("db/review_account")
  FIT_RUN  = SEED_DIR.join("run.fit")
  NAMESPACE = "6f1d7a52-3c0e-4b4c-9a57-2d6f0f6c9b11".freeze

  WEEKS = 20
  PENDING_NAME = "sortie-a-nommer".freeze
  FIT_RUN_KEY = "fit-run".freeze

  # Template GPX files carry this start time; each seeded activity is shifted
  # from it to its own date.
  TEMPLATE_START = Time.utc(2026, 1, 5, 7, 0, 0)

  RIDES = [
    { file: "ride_short.gpx",  name: "Sortie matinale" },
    { file: "ride_medium.gpx", name: "Boucle vallonnée" },
    { file: "ride_long.gpx",   name: "Grande sortie du week-end" }
  ].freeze

  RUNS = [
    { file: "run_5k.gpx",  name: "Footing de récupération" },
    { file: "run_10k.gpx", name: "Sortie longue" }
  ].freeze

  BIKE_NAME = "Vélo de route".freeze
  CHAIN_INTERVAL_KM = 150

  ROUTE_WAYPOINTS = [ [ 2.3522, 48.8566 ], [ 2.4300, 48.8420 ] ].freeze
  ROUTE_NAME = "Boucle du bois de Vincennes".freeze

  def initialize(email:, smoke_email: ENV["SMOKE_ACCOUNT_EMAIL"], password: ENV["REVIEW_ACCOUNT_PASSWORD"], now: Time.current)
    @email = User.normalize_value_for(:email_address, email.to_s)
    @smoke_email = smoke_email.present? ? User.normalize_value_for(:email_address, smoke_email) : nil
    @password = password.presence
    @now = now
  end

  def call
    guard_email!
    user = User.find_by(email_address: @email)
    guard_account!(user) if user
    created = user.nil?

    generated = nil
    ApplicationRecord.transaction do
      if created
        generated = @password || SecureRandom.alphanumeric(20)
        user = User.create!(email_address: @email, password: generated, name: "App Review",
                            email_verified_at: @now)
      end
      seed_gear(user)
      seed_activities(user)
      seed_planned_route(user)
    end

    Result.new(user:, password: generated, created:)
  end

  private

  def guard_email!
    raise Refused, "EMAIL is required" if @email.blank?
    raise Refused, "#{@email} is the smoke account; refusing to touch it" if @smoke_email && @email == @smoke_email
  end

  # An account that already holds something this task did not seed is a real
  # account (or the smoke one under another name): leave it alone.
  def guard_account!(user)
    raise Refused, "#{@email} is an admin account; refusing to seed it" if user.admin?
    raise Refused, "#{@email} has service-account sessions; refusing to seed it" if user.sessions.service_account.exists?

    seeded = user.activities.where(recording_uuid: seed_uuids)
    if user.activities.where.not(id: seeded).exists?
      raise Refused, "#{@email} has activities this task did not create; refusing to seed it"
    end
  end

  def seed_uuids
    (schedule.map { |slot| slot[:key] } + [ FIT_RUN_KEY ]).map { |key| uuid_for(key) }
  end

  def uuid_for(key)
    Digest::UUID.uuid_v5(NAMESPACE, "review-account:#{key}")
  end

  # One slot per seeded activity. Dates are fixed on the first run (relative to
  # it); later runs find the slots by uuid and leave them as they are.
  def schedule
    @schedule ||= begin
      today = @now.to_date
      slots = []

      slots << { key: PENDING_NAME, kind: :ride, template: RIDES.first, date: today - 1, pending: true }

      WEEKS.times do |week|
        monday = today.beginning_of_week - week.weeks
        slots << { key: "ride-#{week}-a", kind: :ride, template: RIDES[week % RIDES.size], date: monday + 1 }
        slots << { key: "ride-#{week}-b", kind: :ride, template: RIDES[(week + 1) % RIDES.size], date: monday + 5 } if week.even?
        slots << { key: "run-#{week}", kind: :run, template: RUNS[week % RUNS.size], date: monday + 3 } if week % 3 != 2
      end

      slots.reject { |slot| slot[:date] > today }
    end
  end

  def seed_gear(user)
    @bike = user.gears.find_or_create_by!(name: BIKE_NAME, kind: "bike") do |gear|
      gear.brand = "Canyon"
      gear.model = "Endurace"
    end
    @bike.update!(default_sports: Gear.sports_for_kind("bike")) if user.gear_defaults.none?

    # Installed before the first seeded ride, with an interval the seeded rides
    # exceed: the service-due state the dashboard and the bell surface.
    @bike.components.find_or_create_by!(kind: "chain", retired_at: nil) do |component|
      component.installed_on = (@now.to_date - (WEEKS + 1).weeks)
      component.service_interval_km = CHAIN_INTERVAL_KM
    end
    @bike.components.find_or_create_by!(kind: "tires", retired_at: nil) do |component|
      component.installed_on = (@now.to_date - 8.weeks)
      component.service_interval_km = 5_000
    end
  end

  def seed_activities(user)
    existing = user.activities.where(recording_uuid: seed_uuids).pluck(:recording_uuid).to_set

    schedule.each do |slot|
      uuid = uuid_for(slot[:key])
      next if existing.include?(uuid)

      activity = build_activity(user, slot, uuid)
      activity.save!
    end

    seed_fit_run(user)
  end

  def build_activity(user, slot, uuid)
    template = slot[:template]
    sport = slot[:kind] == :ride ? :bike : :run
    activity = user.activities.build(
      name: template[:name], sport:, recording_uuid: uuid, location: "Vincennes",
      name_pending: slot[:pending] == true,
      gear: (@bike if slot[:kind] == :ride)
    )
    start = Time.utc(slot[:date].year, slot[:date].month, slot[:date].day, 6 + (Zlib.crc32(slot[:key]) % 3), 30)
    ActivityIngestion.call(activity, StringIO.new(shifted_gpx(template[:file], start)),
                           filename: template[:file], reverse_geocode: false, gear_chosen: true)
  end

  # The vendored FIT sample keeps its own recorded date: a real device file
  # shows the FIT path works, and its date can't be shifted without rewriting
  # the binary.
  def seed_fit_run(user)
    uuid = uuid_for(FIT_RUN_KEY)
    return if user.activities.exists?(recording_uuid: uuid)

    activity = user.activities.build(name: "Course enregistrée sur montre", sport: :run,
                                     recording_uuid: uuid, location: "Vincennes")
    ActivityIngestion.call(activity, StringIO.new(FIT_RUN.binread), filename: "run.fit",
                           reverse_geocode: false, gear_chosen: true)
    activity.save!
  end

  def shifted_gpx(file, start)
    delta = start - TEMPLATE_START
    SEED_DIR.join(file).read.gsub(%r{<time>([^<]+)</time>}) do
      "<time>#{(Time.iso8601(Regexp.last_match(1)) + delta).utc.iso8601}</time>"
    end
  end

  def seed_planned_route(user)
    route = user.planned_routes.find_or_initialize_by(name: ROUTE_NAME)
    return if route.persisted?

    points = GpxExtractor.new(SEED_DIR.join("ride_short.gpx").read).parse_points
    sampled = points.each_slice(6).map(&:first)
    coords = sampled.map { |pt| "#{pt[:lon]} #{pt[:lat]}" }
    meters = sampled.each_cons(2).sum { |a, b| Haversine.distance(a[:lat], a[:lon], b[:lat], b[:lon]) }
    route.assign_attributes(
      sport: "bike", waypoints: ROUTE_WAYPOINTS, routing_profile: PlannedRoute.brouter_profile_for(:bike),
      path: "SRID=4326;LINESTRING(#{coords.join(', ')})",
      distance_meters: meters.round,
      elevation_gain_meters: 180
    )
    route.save!
  end
end
