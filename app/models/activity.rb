class Activity < ApplicationRecord
  include ActivityCharts
  include ActivityMetrics
  include ActivityHeartRateZones
  include ActivityEffortScore
  include ActivityPower

  # Heatmap tile paths are only read in SQL and together outweigh `path`, so
  # loading an activity leaves them behind.
  self.ignored_columns += Heatmap::TILE_PATH_ZOOMS.map { "tile_path_z#{it}" }

  UNKNOWN_LOCATION = "Unknown"

  belongs_to :user
  belongs_to :gear, optional: true
  has_many :activity_data_points, dependent: :destroy
  has_many :best_efforts, dependent: :delete_all, autosave: true
  has_many :segment_efforts, dependent: :delete_all, autosave: true
  has_one :share_preview, as: :record, dependent: :destroy

  has_one_attached :source_file

  enum :sport, %i[
    bike mountain_bike_ride gravel_ride virtual_ride e_bike_ride
    run trail_run virtual_run walk
    hike alpine_ski nordic_ski swim workout
  ].index_by(&:itself)

  enum :visibility, %i[private shareable public].index_by(&:itself), prefix: true

  SPORT_CATEGORY = {
    bike: :cycling, mountain_bike_ride: :cycling, gravel_ride: :cycling,
    virtual_ride: :cycling, e_bike_ride: :cycling,
    run: :running, trail_run: :running, virtual_run: :running, walk: :running,
    hike: :other, alpine_ski: :other, nordic_ski: :other, swim: :other, workout: :other
  }.freeze

  validates :name, :sport, :start_time, :end_time, presence: true
  validate :gear_belongs_to_owner

  # A swim can't have been done on a bike: changing the sport to one the gear
  # doesn't fit drops the gear rather than keep a contradiction.
  before_validation :drop_gear_of_another_kind

  scope :awaiting_name, -> { where(name_pending: true) }

  # Keep every page the owner has open (dashboard + activities list, including
  # the native tabs) in sync without a manual reload. On any create / update /
  # destroy — direct upload, edit, or a background iGPSport/Strava import — push
  # a Turbo morph page-refresh to the owner's stream. Because the layout sets
  # `turbo-refresh-method: morph`, the subscribed page re-renders server-side and
  # morphs in place, so stats, records and lists all refresh together. The
  # `_later` variant coalesces the burst of broadcasts a bulk sync emits.
  after_commit :broadcast_activity_refresh

  # The hidden portion is only computable once the data points are stored.
  after_save -> { SegmentEffort.refresh_privacy(self) }, if: :segment_effort_privacy_stale?

  def broadcast_activity_refresh
    broadcast_refresh_later_to(user, :activities)
  end

  def path_geojson
    return unless path
    {
      type: "Feature",
      geometry: {
        type: "LineString",
        properties: {},
        coordinates: path.points.map do |point|
          [ point.x, point.y ]
        end
      }
    }.to_json
  end

  # Douglas-Peucker tolerance (degrees, ~10 m) for the track sent to native.
  TRACK_SIMPLIFY_TOLERANCE = 0.0001

  # GeoJSON LineString of the path simplified in SQL, coordinates to 6 decimals.
  def simplified_track_geojson
    self.class.where(id:).pick(Arel.sql("ST_AsGeoJSON(ST_Simplify(path, #{TRACK_SIMPLIFY_TOLERANCE}), 6)"))
  end

  # Seconds since the start of the activity at each located point, in track
  # order — what a best or segment effort's start/end index refers to.
  def located_elapsed_seconds
    activity_data_points.where.not(location: nil).order(:recorded_at, :id).pluck(:recorded_at)
                        .map { |recorded_at| (recorded_at - start_time).round }
  end

  def active_time_duration
    ActiveSupport::Duration.parse(active_time)
  end

  def duration
    ActiveSupport::Duration.build((end_time - start_time).to_i)
  end

  def sport_category
    SPORT_CATEGORY.fetch(sport.to_sym)
  end

  def plannable_route?
    PlannedRoute.sports.key?(sport) && path.present? && path.num_points >= 2
  end

  def path_coordinates
    return [] unless path
    path.points.map { |point| [ point.x, point.y ] }
  end

  def sport_icon_name
    { cycling: "bike", running: "sport-shoe", other: "zap" }.fetch(sport_category)
  end

  def segment_effort_privacy_stale?
    previously_new_record? || saved_change_to_visibility? || saved_change_to_map_hidden? ||
      association(:segment_efforts).target.any?(&:previously_new_record?)
  end

  def shareable_link?
    visibility_shareable? || visibility_public?
  end

  private

  def gear_belongs_to_owner
    errors.add(:gear, :invalid) if gear && gear.user_id != user_id
  end

  def drop_gear_of_another_kind
    self.gear = nil if gear && sport.present? && Gear.kind_for_sport(sport) != gear.kind
  end
end
