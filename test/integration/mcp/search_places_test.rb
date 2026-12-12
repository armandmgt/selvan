require "test_helper"

class Mcp::SearchPlacesTest < ActionDispatch::IntegrationTest
  MAPTILER_GEOCODING = %r{\Ahttps://api\.maptiler\.com/geocoding/}

  setup do
    @session = sessions(:assistant_read)
    travel_to Time.zone.local(2026, 1, 10, 9, 0, 0)
  end

  test "returns the places MapTiler finds, biased toward near" do
    maptiler = stub_request(:get, "https://api.maptiler.com/geocoding/Col%20du%20Galibier.json")
      .with(query: hash_including(proximity: "6.4,45.1", limit: "5"))
      .to_return(status: 200, body: file_fixture("maptiler/forward_geocode_galibier.json").read,
                 headers: { "Content-Type" => "application/json" })

    result = mcp_call("search_places", { query: "Col du Galibier", near: [ 6.4, 45.1 ] }, session: @session)

    assert_requested maptiler
    assert_not result["isError"]
    assert_equal [
      { "name" => "Col du Galibier, Valloire, Savoie, France", "kind" => "poi", "coordinates" => [ 6.4078, 45.0641 ] },
      { "name" => "Route du Galibier, Valloire, Savoie, France", "kind" => "road", "coordinates" => [ 6.4213, 45.1102 ] }
    ], result.dig("structuredContent", "places")
    assert_equal result["structuredContent"], JSON.parse(result["content"].first["text"])
  end

  test "nothing found is a success with no places" do
    stub_maptiler(status: 200, body: { type: "FeatureCollection", features: [] }.to_json)

    result = mcp_call("search_places", { query: "Nulle part" }, session: @session)

    assert_not result["isError"]
    assert_equal({ "places" => [] }, result["structuredContent"])
  end

  test "a MapTiler timeout is geocoding_failed" do
    stub_request(:get, MAPTILER_GEOCODING).to_timeout

    assert_error "geocoding_failed", mcp_call("search_places", { query: "Valloire" }, session: @session)
  end

  test "a MapTiler 5xx is geocoding_failed" do
    stub_maptiler(status: 502, body: "Bad gateway")

    assert_error "geocoding_failed", mcp_call("search_places", { query: "Valloire" }, session: @session)
  end

  test "the 61st search in 10 minutes across a rider's assistants is rate_limited without calling MapTiler" do
    maptiler = stub_maptiler(status: 200, body: { features: [] }.to_json)

    with_counting_cache do
      30.times { mcp_call("search_places", { query: "Valloire" }, session: @session) }
      30.times { mcp_call("search_places", { query: "Valloire" }, session: sessions(:assistant_write)) }

      result = mcp_call("search_places", { query: "Valloire" }, session: @session)

      assert_error "rate_limited", result
      assert_match(/retry after \d+ seconds/i, result.dig("structuredContent", "message"))
      assert_requested maptiler, times: 60
    end
  end

  test "another rider's searches don't count toward the limit" do
    stub_maptiler(status: 200, body: { features: [] }.to_json)
    other = users(:two).sessions.create!(kind: :assistant, oauth_client_id: "https://assistant.example/oauth/client.json",
                                         client_name: "Autre assistant", scopes: [ "read" ])

    with_counting_cache do
      60.times { mcp_call("search_places", { query: "Valloire" }, session: @session) }

      assert_not mcp_call("search_places", { query: "Valloire" }, session: other)["isError"]
    end
  end

  test "the limit resets after 10 minutes" do
    stub_maptiler(status: 200, body: { features: [] }.to_json)

    with_counting_cache do
      61.times { mcp_call("search_places", { query: "Valloire" }, session: @session) }

      travel 10.minutes do
        assert_not mcp_call("search_places", { query: "Valloire" }, session: @session)["isError"]
      end
    end
  end

  test "is a read-only tool with a strict output schema" do
    mcp_post mcp_modern_body("tools/list"), session: @session, headers: { "Mcp-Method" => "tools/list" }

    tool = response.parsed_body.dig("result", "tools").find { it["name"] == "search_places" }
    assert_equal true, tool.dig("annotations", "readOnlyHint")
    assert_equal %w[query], tool.dig("inputSchema", "required")

    schema = tool.fetch("outputSchema")
    place = schema.dig("properties", "places", "items")
    [ schema, place ].each do |object|
      assert_equal false, object["additionalProperties"]
      assert_equal object["properties"].keys.sort, object["required"].sort
    end
  end

  private
    def stub_maptiler(status:, body:)
      stub_request(:get, MAPTILER_GEOCODING)
        .to_return(status: status, body: body, headers: { "Content-Type" => "application/json" })
    end

    def assert_error(code, result)
      assert_equal true, result["isError"]
      assert_equal code, result.dig("structuredContent", "code")
    end

    # The test cache is a null store, which never counts.
    def with_counting_cache
      original = Rails.cache
      Rails.cache = ActiveSupport::Cache::MemoryStore.new
      yield
    ensure
      Rails.cache = original
    end
end
