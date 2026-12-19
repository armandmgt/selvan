class NominatimClient
  include HTTParty

  base_uri "https://api.maptiler.com"
  headers "User-Agent" => "Selvan"

  # MapTiler context ids, most specific first. The first one present in the
  # response wins, so a rural point resolves to its town/commune rather than
  # falling all the way back to the region (e.g. "France métropolitaine").
  PLACE_PRIORITY = %w[
    locality municipality place joint_municipality
    county subregion region country
  ].freeze

  FORWARD_LIMIT = 5

  TIMEOUTS = { open_timeout: 3, read_timeout: 5 }.freeze

  REQUEST_ERRORS = [ Timeout::Error, SocketError, SystemCallError, EOFError, OpenSSL::SSL::SSLError,
                     JSON::ParserError ].freeze

  class Error < StandardError; end

  # coordinates: [lng, lat]. kind: MapTiler's place type (municipality, poi, address, …).
  Place = Data.define(:name, :kind, :coordinates)

  # Returns the most specific place name for the coordinates, nil when there is
  # none, or raises Error when the lookup itself fails.
  def reverse_geocode(lat, lon)
    response = self.class.get(
      "/geocoding/#{lon},#{lat}.json",
      query: { key: Rails.application.credentials.maptiler_api_key }, **TIMEOUTS
    )

    Rails.logger.info "maptiler reverse geocode response: #{response.inspect}"
    raise Error, "MapTiler reverse geocoding failed (#{response.code})" unless response.success?

    best_place(response["features"]&.first)
  rescue *REQUEST_ERRORS => e
    raise Error, "MapTiler reverse geocoding failed: #{e.class}"
  end

  # Returns up to FORWARD_LIMIT places matching the query, or raises Error.
  # near: optional [lng, lat] the results are biased toward.
  def forward_geocode(query, near: nil)
    response = self.class.get(
      "/geocoding/#{ERB::Util.url_encode(query)}.json",
      query: { key: Rails.application.credentials.maptiler_api_key, limit: FORWARD_LIMIT, proximity: near&.join(",") }.compact,
      **TIMEOUTS
    )
    raise Error, "MapTiler forward geocoding failed (#{response.code})" unless response.success?

    Array(response["features"]).map do |feature|
      Place.new(name: feature["place_name"].presence || feature["text"], kind: Array(feature["place_type"]).first,
                coordinates: feature["center"])
    end
  rescue *REQUEST_ERRORS => e
    raise Error, "MapTiler forward geocoding failed: #{e.class}"
  end

  private

  def best_place(feature)
    return unless feature

    by_kind = {}
    Array(feature["context"]).each do |entry|
      kind = entry["id"].to_s.split(".").first
      by_kind[kind] ||= entry["text"]
    end

    PLACE_PRIORITY.each { |kind| return by_kind[kind] if by_kind[kind].present? }

    # Fall back to the feature's own name unless it's just a road segment.
    feature["text"].presence unless Array(feature["place_type"]).include?("road")
  end
end
