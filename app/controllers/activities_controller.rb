class ActivitiesController < ApplicationController
  before_action :set_activity, only: %i[ show edit update destroy ]

  # Douglas-Peucker tolerance (degrees, ~33 m) for the list thumbnails. The cards
  # only draw a 60-point SVG polyline, so the full ~4k-point track is wasted
  # transfer + RGeo allocation. Simplifying in SQL cuts the index payload ~40×.
  THUMBNAIL_SIMPLIFY_TOLERANCE = 0.0003

  # Keyset page size of the native list (`GET /activities.json`).
  class_attribute :json_page_size, default: 30

  def index
    respond_to do |format|
      format.html { @activities = thumbnail_activities }
      # Same query as the web list, paged by keyset for the native one.
      format.json { @pagy, @activities = pagy(:keyset, thumbnail_activities, limit: json_page_size) }
    end
  end

  def show
    # Zones, band and efforts change without touching the activity row, so
    # their sources go into the ETag too.
    fresh_when etag: [ @activity, @activity.user, @activity.gear,
                       @activity.best_efforts.maximum(:updated_at),
                       @activity.segment_efforts.maximum(:updated_at) ] if request.format.json?
  end

  def new
    @activity = Activity.new
  end

  def edit
  end

  def create
    # The shell learns of success only once the review page reports back, so a
    # process killed in between would otherwise upload the ride twice.
    if (replay = replayed_recording)
      return respond_with_created(replay)
    end

    attrs = activity_params
    @activity = Current.user.activities.new(attrs)
    upload = attrs[:source_file]

    # No time fallbacks: a rider's upload of a timeless file must still fail
    # validation as a 422 rather than be silently stamped with the current time.
    ActivityIngestion.call(@activity, upload, filename: upload.try(:original_filename),
                                              gear_chosen: attrs.key?(:gear_id))

    if @activity.save
      respond_with_created(@activity)
    else
      respond_to do |format|
        format.html do
          flash.now[:alert] = "L'activité n'a pas pu être créée : #{@activity.errors.full_messages.to_sentence}."
          render :new, status: :unprocessable_content
        end
        # Predates the error envelope; kept until MINIMUM_NATIVE_BUILD is past the builds that read it.
        format.json { render json: { errors: @activity.errors.full_messages }, status: :unprocessable_content } # rubocop:disable Selvan/RenderJsonBody
      end
    end
  rescue ActiveRecord::RecordNotUnique
    (replay = replayed_recording) ? respond_with_created(replay) : raise
  end

  # One partial update for the activity (ADR 0009): only the sent fields change,
  # and naming the activity is what clears `name_pending`. The web's inline
  # controls (name prompt, visibility) answer with a Turbo Stream, the edit form
  # redirects, and JSON renders `update.json.jbuilder`.
  def update
    if @activity.update(activity_update_params)
      respond_to do |format|
        format.turbo_stream { render_inline_update } if inline_update?
        format.html do
          redirect_to @activity, notice: ("Activité mise à jour." unless visibility_only_update?), status: :see_other
        end
        format.json
      end
    else
      respond_to do |format|
        format.html do
          flash.now[:alert] = "L'activité n'a pas pu être mise à jour : #{@activity.errors.full_messages.to_sentence}."
          render :edit, status: :unprocessable_content
        end
        format.json { render_json_validation_failed(@activity) }
      end
    end
  end

  def destroy
    @activity.destroy!
    respond_to do |format|
      format.html { redirect_to activities_path, notice: "Activité supprimée.", status: :see_other }
      format.json { head :no_content }
    end
  end

  private

  def inline_update?
    params[:from] == "name_prompt" || visibility_only_update?
  end

  # Select every column except the heavy `path`, then re-add a simplified
  # `path` under the same name so `route_thumbnail` casts it to RGeo as usual.
  def thumbnail_activities
    columns = Activity.column_names - [ "path" ]
    Current.user.activities
      .select(*columns, Arel.sql("ST_Simplify(path, #{THUMBNAIL_SIMPLIFY_TOLERANCE}) AS path"))
      .order(start_time: :desc, id: :desc)
  end

  def visibility_only_update?
    params[:activity].respond_to?(:keys) && params[:activity].keys == [ "visibility" ]
  end

  def render_inline_update
    if params[:from] == "name_prompt"
      @pending_activities = Current.user.activities.awaiting_name.order(start_time: :desc)
      render :update
    else
      render turbo_stream: turbo_stream.replace(
        helpers.dom_id(@activity, :share_section),
        partial: "activities/share_section",
        locals: { activity: @activity }
      )
    end
  end

  def replayed_recording
    uuid = activity_params[:recording_uuid].presence
    uuid && Current.user.activities.find_by(recording_uuid: uuid)
  end

  def respond_with_created(activity)
    respond_to do |format|
      format.html { redirect_to activity, notice: "Activité créée avec succès." }
      # The offline upload queue's body; predates the Jbuilder rule.
      format.json { render json: { id: activity.id, url: activity_url(activity) }, status: :created, location: activity } # rubocop:disable Selvan/RenderJsonBody
    end
  end

  def set_activity
    @activity = Current.user.activities.find(params[:id])
  end

  # `activity[fit_file]` stays accepted as an alias for `activity[source_file]`:
  # builds predating ADR 0003 still carry the deleted native uploader and POST
  # the old name. See ADR 0005. `source_file` wins when both are sent.
  def activity_params
    permitted = params.expect(activity: [ :name, :description, :sport, :visibility,
                                          :map_hidden, :source_file, :fit_file, :recording_uuid, :gear_id ])
    alias_upload = permitted.delete(:fit_file)
    permitted[:source_file] ||= alias_upload if alias_upload

    # A form always sends the key, so an unnamed upload arrives as "" — which
    # would defeat the `name ||=` fallback to the file's own track name.
    permitted[:name] = nil if permitted.key?(:name) && permitted[:name].blank?
    permitted
  end

  # What an owner can change after ingestion. The file and `recording_uuid` are
  # set once, at upload: nothing re-ingests a file attached later.
  def activity_update_params
    permitted = params.expect(activity: [ :name, :description, :sport, :visibility, :map_hidden, :gear_id ])
    permitted[:name_pending] = false if permitted.key?(:name)
    permitted
  end
end
