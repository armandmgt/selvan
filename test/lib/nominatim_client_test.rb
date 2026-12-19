require "test_helper"

class NominatimClientTest < ActiveSupport::TestCase
  test "asks MapTiler for the coordinates as lon,lat" do
    stub_reverse_geocode

    NominatimClient.new.reverse_geocode(48.8566, 2.3522)

    assert_requested :get, %r{\Ahttps://api\.maptiler\.com/geocoding/2\.3522,48\.8566\.json}
  end

  test "picks the most specific place over the county, region and country" do
    stub_maptiler_geocoding(body: fixture("reverse_geocode_town"))

    assert_equal "Paris", NominatimClient.new.reverse_geocode(48.8566, 2.3522)
  end

  test "follows PLACE_PRIORITY rather than the order of the context" do
    body = JSON.parse(fixture("reverse_geocode_town"))
    body["features"].first["context"] = [
      { "id" => "country.1",          "text" => "France" },
      { "id" => "region.3001",        "text" => "Île-de-France" },
      { "id" => "municipality.7444",  "text" => "Fontainebleau" },
      { "id" => "locality.9",         "text" => "Le Bas-Bréau" }
    ]
    stub_maptiler_geocoding(body: body.to_json)

    assert_equal "Le Bas-Bréau", NominatimClient.new.reverse_geocode(48.40, 2.70)
  end

  test "falls back to the county when there is no town" do
    stub_maptiler_geocoding(body: fixture("reverse_geocode_rural"))

    assert_equal "Seine-et-Marne", NominatimClient.new.reverse_geocode(48.40, 2.70)
  end

  test "falls back to the feature's own name when the context has no place" do
    body = JSON.parse(fixture("reverse_geocode_road_only"))
    body["features"].first.merge!("text" => "Lac de Guerlédan", "place_type" => [ "poi" ])
    stub_maptiler_geocoding(body: body.to_json)

    assert_equal "Lac de Guerlédan", NominatimClient.new.reverse_geocode(48.20, -3.05)
  end

  test "does not fall back to a road's name" do
    stub_maptiler_geocoding(body: fixture("reverse_geocode_road_only"))

    assert_nil NominatimClient.new.reverse_geocode(0.0, 0.0)
  end

  test "returns nil when nothing is found" do
    stub_maptiler_geocoding(body: { type: "FeatureCollection", features: [] }.to_json)

    assert_nil NominatimClient.new.reverse_geocode(0.0, 0.0)
  end

  test "a reverse lookup fails on a non-success response" do
    stub_maptiler_geocoding(body: { message: "Invalid key" }.to_json, status: 403)

    assert_raises(NominatimClient::Error) { NominatimClient.new.reverse_geocode(48.8566, 2.3522) }
  end

  test "a reverse lookup fails on a timeout or a network error" do
    [ Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, EOFError, OpenSSL::SSL::SSLError ].each do |error|
      stub_request(:get, ReverseGeocodeHelper::MAPTILER_GEOCODING).to_raise(error)

      assert_raises(NominatimClient::Error, error.name) { NominatimClient.new.reverse_geocode(48.8566, 2.3522) }
    end
  end

  test "searches a place by name, biased toward a point, at most five results" do
    stub = stub_forward_geocode("Col du Galibier", proximity: "6.4,45.1")

    places = NominatimClient.new.forward_geocode("Col du Galibier", near: [ 6.4, 45.1 ])

    assert_requested stub
    assert_equal [
      NominatimClient::Place.new(name: "Col du Galibier, Valloire, Savoie, France", kind: "poi", coordinates: [ 6.4078, 45.0641 ]),
      NominatimClient::Place.new(name: "Route du Galibier, Valloire, Savoie, France", kind: "road", coordinates: [ 6.4213, 45.1102 ])
    ], places
  end

  test "searches without a bias when no point is given" do
    stub_request(:get, %r{\Ahttps://api\.maptiler\.com/geocoding/Valloire\.json})
      .with { |request| !request.uri.query_values.key?("proximity") }
      .to_return(status: 200, body: { features: [] }.to_json, headers: { "Content-Type" => "application/json" })

    assert_equal [], NominatimClient.new.forward_geocode("Valloire")
  end

  test "a forward search fails on a 5xx" do
    stub_request(:get, %r{\Ahttps://api\.maptiler\.com/geocoding/}).to_return(status: 503, body: "")

    assert_raises(NominatimClient::Error) { NominatimClient.new.forward_geocode("Valloire") }
  end

  test "a forward search fails on a timeout" do
    stub_request(:get, %r{\Ahttps://api\.maptiler\.com/geocoding/}).to_timeout

    assert_raises(NominatimClient::Error) { NominatimClient.new.forward_geocode("Valloire") }
  end

  private

  def stub_forward_geocode(query, **params)
    stub_request(:get, "https://api.maptiler.com/geocoding/#{ERB::Util.url_encode(query)}.json")
      .with(query: hash_including(limit: "5", **params))
      .to_return(status: 200, body: fixture("forward_geocode_galibier"), headers: { "Content-Type" => "application/json" })
  end

  def fixture(name)
    file_fixture("maptiler/#{name}.json").read
  end
end
