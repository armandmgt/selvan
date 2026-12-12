class PlannedRoutesController < ApplicationController
  # Comfortably above a 5-hour 1 Hz ride export (~2.5 MB), and small enough that
  # building a Nokogiri DOM stays cheap inside the request.
  MAX_GPX_BYTES = 5.megabytes
  MAX_SEEDED_WAYPOINTS = 20

  # Inline controls on the show page, keyed by the attributes they submit, and
  # the section a Turbo Stream reply replaces for each.
  INLINE_SECTIONS = {
    %w[ visibility ] => { id: :share_section, partial: "planned_routes/share_section" },
    %w[ tags ]       => { id: :tags_section,  partial: "planned_routes/tags_section" }
  }.freeze

  before_action :set_planned_route, only: %i[ show edit update destroy copy ]

  def index
    @tag_names = Current.user.tag_names
    @selected_tags = PlannedRoute.normalize_tags(params[:tags])
    @planned_routes = Current.user.planned_routes.tagged_with_all(@selected_tags).recent
  end

  def show
    respond_to do |format|
      format.html
      format.json
      format.gpx do
        send_data @planned_route.to_gpx,
                  filename: "#{@planned_route.name.parameterize.presence || 'route'}.gpx",
                  type: "application/gpx+xml"
      end
    end
  end

  def new
    @planned_route = Current.user.planned_routes.new(sport: params[:sport].presence || "bike")
  end

  def create
    @planned_route = Current.user.planned_routes.new(planned_route_params)
    persist_with_routing(@planned_route, success_flash: t("planned_route.flash.created"), render_on_error: :new)
  end

  def edit
  end

  # Partial (ADR 0009): only the attributes sent are changed, and BRouter only
  # re-routes when waypoints or sport actually change. Inline controls submit as
  # Turbo Stream and get just their section back.
  def update
    @planned_route.assign_attributes(planned_route_params)
    persist_with_routing(@planned_route, success_flash: t("planned_route.flash.updated"), render_on_error: :edit)
  end

  # The editor's current name, sport and waypoints become a new private route
  # with the original's tags; the original keeps its last saved state. On an
  # error the original's editor comes back, still holding the unsaved edits.
  def copy
    @planned_route.assign_attributes(planned_route_params.slice("name", "sport", "waypoints"))
    @copy = Current.user.planned_routes.new(
      @planned_route.slice(:sport, :waypoints, :tags).merge(name: copy_name(@planned_route))
    )
    persist_with_routing(@copy, success_flash: t("planned_route.flash.copied"), render_on_error: :edit)
  end

  def destroy
    @planned_route.destroy!
    respond_to do |format|
      format.html { redirect_to planned_routes_path, notice: t("planned_route.flash.deleted"), status: :see_other }
      format.json { head :no_content }
    end
  end

  # Multipart. Body: gpx_source=<file>
  # Returns: { waypoints: [[lon, lat], ...], name: String|nil }
  #
  # Deliberately does no routing — the client feeds the waypoints back through
  # #preview, so an import stays one cheap call and undo/redo keep working.
  def import_gpx
    upload = params[:gpx_source]
    return render_gpx_error(:gpx_missing) unless upload.respond_to?(:read) && upload.respond_to?(:original_filename)
    return render_gpx_error(:gpx_invalid_type) unless upload.original_filename.to_s.downcase.end_with?(".gpx")
    return render_gpx_error(:gpx_too_large, status: :content_too_large) if upload.size.to_i > MAX_GPX_BYTES

    extractor = GpxExtractor.new(upload.read)
    return render_gpx_error(:gpx_unreadable) unless extractor.gpx?

    points = extractor.parse_points.map { |point| [ point[:lon], point[:lat] ] }
    return render_gpx_error(:gpx_no_points) if points.length < 2

    @waypoints = RouteSimplifier.call(points, max_points: MAX_SEEDED_WAYPOINTS)
    @name = extractor.track_name
    render :import_gpx, formats: :json
  rescue Nokogiri::XML::SyntaxError, EncodingError => e
    Rails.logger.info("GPX import rejected: #{e.class}: #{e.message}")
    render_gpx_error(:gpx_unreadable)
  end

  # JSON. Body: { sport: "bike", waypoints: [[lon, lat], ...] }
  # Returns: { coordinates:, distance_meters:, elevation_gain_meters:, elevation_samples: }
  # Errors use the envelope: invalid_input, too_many_waypoints, no_route (422), routing_failed (502).
  def preview
    sport, waypoints = parse_preview_body

    return render_json_error(:invalid_input, status: :unprocessable_content) unless PlannedRoute.sports.key?(sport)

    if waypoints.length > PlannedRoute::MAX_WAYPOINTS
      return render_json_error(:too_many_waypoints, status: :unprocessable_content)
    end

    return render_json_error(:invalid_input, status: :unprocessable_content) unless valid_waypoints?(waypoints)

    @result = RoutePlanner.new(sport: sport, waypoints: waypoints).call
    render :preview, formats: :json
  rescue BRouterClient::NoRouteFound
    render_json_error :no_route, status: :unprocessable_content
  rescue BRouterClient::Error => e
    Rails.logger.warn("BRouter failed: #{e.message}")
    render_json_error :routing_failed, status: :bad_gateway
  end

  private

  def set_planned_route
    @planned_route = Current.user.planned_routes.find(params[:id])
  end

  def copy_name(source)
    source.name_changed? ? source.name : t("planned_route.form.copy_suffix", name: source.name)
  end

  def persist_with_routing(planned_route, success_flash:, render_on_error:)
    return render_invalid(planned_route, render_on_error) if planned_route.invalid?

    route!(planned_route) if routing_inputs_changed?(planned_route)

    if planned_route.save
      respond_after_save(planned_route, success_flash)
    else
      render_invalid(planned_route, render_on_error)
    end
  rescue BRouterClient::NoRouteFound
    render_routing_error(:no_route, :unprocessable_content, render_on_error)
  rescue BRouterClient::Error => e
    Rails.logger.warn("BRouter failed: #{e.message}")
    render_routing_error(:routing_failed, :bad_gateway, render_on_error)
  end

  def render_invalid(planned_route, render_on_error)
    section = inline_section
    return render_invalid_inline(planned_route, section) if section

    respond_to do |format|
      format.json { render_json_validation_failed(planned_route) }
      format.any do
        flash.now[:alert] = error_sentence(planned_route)
        @planned_route.errors.merge!(planned_route.errors) unless planned_route.equal?(@planned_route)
        render render_on_error, status: :unprocessable_content
      end
    end
  end

  # The web re-renders the form (422); JSON gets the envelope, 502 when BRouter is down.
  def render_routing_error(code, json_status, render_on_error)
    respond_to do |format|
      format.json { render_json_error code, status: json_status }
      format.any do
        flash.now[:alert] = t("planned_route.errors.#{code}")
        render render_on_error, status: :unprocessable_content
      end
    end
  end

  # An inline control that fails validation gets its own section back with the
  # error, rather than the whole edit page.
  def render_invalid_inline(planned_route, section)
    error = error_sentence(planned_route)
    planned_route.restore_attributes
    render turbo_stream: turbo_stream.replace(
      helpers.dom_id(planned_route, section[:id]),
      partial: section[:partial],
      locals: { planned_route: planned_route, error: error }
    ), status: :unprocessable_content
  end

  def inline_section
    INLINE_SECTIONS[planned_route_params.keys.sort] if request.format.turbo_stream?
  end

  def routing_inputs_changed?(planned_route)
    planned_route.new_record? ||
      planned_route.will_save_change_to_waypoints? ||
      planned_route.will_save_change_to_sport?
  end

  def route!(planned_route)
    result = RoutePlanner.new(sport: planned_route.sport, waypoints: planned_route.waypoints).call
    planned_route.assign_attributes(
      path: result.path_wkt,
      distance_meters: result.distance_meters,
      elevation_gain_meters: result.elevation_gain_meters,
      elevation_samples: result.elevation_samples,
      routing_profile: result.profile
    )
  end

  def respond_after_save(planned_route, success_flash)
    section = inline_section

    return render_saved_route(planned_route) if request.format.json?

    if section
      render turbo_stream: turbo_stream.replace(
        helpers.dom_id(planned_route, section[:id]),
        partial: section[:partial],
        locals: { planned_route: planned_route }
      )
    else
      redirect_to planned_route, notice: success_flash
    end
  end

  # The saved route's summary: create.json.jbuilder / update.json.jbuilder.
  def render_saved_route(planned_route)
    render action_name, status: planned_route.previously_new_record? ? :created : :ok
  end

  # Only the keys actually sent come back, so an update leaves the rest alone.
  # `waypoints` appears only when `waypoints_json` was sent; a sent-but-blank or
  # malformed value becomes [] so validation rejects it.
  def planned_route_params
    @planned_route_params ||= begin
      raw = params.require(:planned_route)
      permitted = raw.permit(:name, :sport, :visibility, :waypoints_json, tags: []).to_h
      if permitted.key?("waypoints_json")
        permitted["waypoints"] = parse_waypoints_json(permitted.delete("waypoints_json"))
      elsif raw.key?(:waypoints)
        permitted["waypoints"] = json_waypoints(raw[:waypoints])
      end
      permitted
    end
  end

  # JSON bodies carry waypoints as a real array. Strong parameters can't permit
  # an array of arrays, so only the shape is kept here and the model's
  # validation rejects anything that isn't [[lon, lat], ...] numbers. Anything
  # else sent in its place becomes an invalid (empty) list.
  def json_waypoints(raw)
    return [] unless raw.is_a?(Array)

    raw.map { |pair| pair.is_a?(Array) ? pair : nil }
  end

  def parse_waypoints_json(raw)
    raw.present? ? JSON.parse(raw) : []
  rescue JSON::ParserError
    []
  end

  # Accepts both encodings this endpoint sees: a JSON body (where Rails has
  # already deserialized params[:waypoints] into an Array) and a form-encoded
  # JSON string. Coordinates are converted strictly — Float(_, exception: false)
  # yields nil for garbage so valid_waypoints? rejects it, where to_f would have
  # silently routed "abc" as 0.0.
  def parse_preview_body
    raw = params[:waypoints]
    raw = JSON.parse(raw) if raw.is_a?(String)

    waypoints = Array(raw).map do |pair|
      pair.is_a?(Array) ? pair.map { |value| Float(value, exception: false) } : pair
    end

    [ params[:sport].to_s, waypoints ]
  rescue JSON::ParserError
    [ params[:sport].to_s, [] ]
  end

  def valid_waypoints?(waypoints)
    waypoints.length >= 2 && waypoints.all? do |pair|
      pair.is_a?(Array) && pair.length == 2 && pair.all?(Numeric) &&
        pair[0].between?(-180, 180) && pair[1].between?(-90, 90)
    end
  end

  def render_gpx_error(code, status: :unprocessable_content)
    render_json_error code, status: status
  end

  def error_sentence(record)
    "#{t('planned_route.errors.invalid')} #{record.errors.full_messages.to_sentence}."
  end
end
