require "test_helper"

class McpEndpointTest < ActionDispatch::IntegrationTest
  RESOURCE_METADATA_URL = "https://www.example.com/.well-known/oauth-protected-resource/mcp"

  setup { @session = sessions(:assistant_read) }

  test "a request without a token is challenged towards the protected-resource metadata" do
    mcp_post mcp_modern_body("tools/list"), headers: { "Mcp-Method" => "tools/list" }

    assert_response :unauthorized
    assert_includes response.headers["WWW-Authenticate"], %(resource_metadata="#{RESOURCE_METADATA_URL}")
  end

  test "native and service-account bearers are refused" do
    native = bearer_for(users(:one))
    service_account = { "Authorization" => "Bearer #{Session.create!(kind: :service_account).generate_token_for(:service_account_api)}" }

    [ native, service_account ].each do |bearer|
      mcp_post mcp_modern_body("tools/list"), headers: { "Mcp-Method" => "tools/list", **bearer }
      assert_response :unauthorized
    end
  end

  test "an expired access token is refused" do
    bearer = mcp_bearer_for(@session)

    travel AssistantSession::ACCESS_TOKEN_TTL + 1.minute do
      mcp_post mcp_modern_body("tools/list"), headers: { "Mcp-Method" => "tools/list", **bearer }
    end
    assert_response :unauthorized
  end

  test "GET is not served" do
    get "/mcp", headers: { "Accept" => "text/event-stream", **mcp_bearer_for(@session) }

    assert_response :method_not_allowed
  end

  test "the protected-resource metadata lists the scopes and the authorization server" do
    get "/.well-known/oauth-protected-resource/mcp"

    assert_response :success
    assert_equal "https://www.example.com/mcp", response.parsed_body["resource"]
    assert_equal [ "https://www.example.com" ], response.parsed_body["authorization_servers"]
    assert_equal %w[read planned_routes:write], response.parsed_body["scopes_supported"]
  end

  test "the handshake era: initialize, then a tool call without a session id" do
    mcp_post({ jsonrpc: "2.0", id: 1, method: "initialize",
               params: { protocolVersion: HANDSHAKE_PROTOCOL_VERSION, capabilities: {}, clientInfo: { name: "test", version: "1" } } },
             session: @session, protocol_version: nil)

    assert_response :success
    assert_nil response.headers["Mcp-Session-Id"]
    assert_equal HANDSHAKE_PROTOCOL_VERSION, response.parsed_body.dig("result", "protocolVersion")
    assert_equal Mcp::Server::INSTRUCTIONS, response.parsed_body.dig("result", "instructions")

    mcp_post({ jsonrpc: "2.0", id: 2, method: "tools/call", params: { name: "get_athlete", arguments: {} } },
             session: @session, protocol_version: HANDSHAKE_PROTOCOL_VERSION)

    assert_response :success
    assert_equal false, response.parsed_body.dig("result", "isError")
    assert_equal "Europe/Paris", response.parsed_body.dig("result", "structuredContent", "time_zone")
  end

  test "initialize names the server Selvan with its icons and website" do
    mcp_post({ jsonrpc: "2.0", id: 1, method: "initialize",
               params: { protocolVersion: "2025-11-25", capabilities: {}, clientInfo: { name: "test", version: "1" } } },
             session: @session, protocol_version: nil)

    server_info = response.parsed_body.dig("result", "serverInfo")
    assert_equal "Selvan", server_info["title"]
    assert_equal "https://www.example.com", server_info["websiteUrl"]
    assert_equal [ "https://www.example.com/icon.svg", "https://www.example.com/icon-512.png" ],
                 server_info["icons"].pluck("src")
  end

  test "the sessionless era serves a tool call" do
    result = mcp_call("get_athlete", session: @session)

    assert_equal false, result["isError"]
    assert_equal "Europe/Paris", result.dig("structuredContent", "time_zone")
  end

  test "the server instructions" do
    assert_equal <<~TEXT.squish, Mcp::Server::INSTRUCTIONS
      Quantities are SI units, named by their key's suffix (distance_m, moving_time_s, avg_speed_mps, power_w, heart_rate_bpm).
      Timestamps are ISO 8601 with the Europe/Paris offset.
      Names the rider typed (activities, routes, gear) are returned verbatim, usually in French.
      New planned routes are private.
      When the rider names places, call search_places before create_planned_route.
      Share the url a tool returns so the rider can open it in Selvan.
    TEXT
  end

  test "only the tools the session's scopes allow are listed" do
    with_tools(Mcp::Tools::GetAthlete, write_probe_tool) do
      mcp_post mcp_modern_body("tools/list"), session: sessions(:assistant_read), headers: { "Mcp-Method" => "tools/list" }
      assert_equal %w[get_athlete], response.parsed_body.dig("result", "tools").pluck("name")

      mcp_post mcp_modern_body("tools/list"), session: sessions(:assistant_write), headers: { "Mcp-Method" => "tools/list" }
      assert_equal %w[get_athlete write_probe], response.parsed_body.dig("result", "tools").pluck("name")
    end
  end

  test "calling a tool beyond the session's scopes is a 403 insufficient_scope" do
    with_tools(Mcp::Tools::GetAthlete, write_probe_tool) do
      mcp_post mcp_modern_body("tools/call", name: "write_probe", arguments: {}), session: sessions(:assistant_read),
               headers: { "Mcp-Method" => "tools/call", "Mcp-Name" => "write_probe" }

      assert_response :forbidden
      assert_includes response.headers["WWW-Authenticate"], %(error="insufficient_scope")
      assert_includes response.headers["WWW-Authenticate"], %(scope="planned_routes:write")

      assert_equal({ "written" => true }, mcp_call("write_probe", session: sessions(:assistant_write))["structuredContent"])
    end
  end

  test "a call stamps last_used_at at most once an hour" do
    @session.update_columns(last_used_at: nil)

    mcp_call("get_athlete", session: @session)
    first = @session.reload.last_used_at
    assert_not_nil first

    travel 59.minutes do
      mcp_call("get_athlete", session: @session)
      assert_equal first, @session.reload.last_used_at
    end
  end

  test "the 121st call in a minute is a 429 with Retry-After" do
    with_counting_rate_limit_store do
      120.times { mcp_call("get_athlete", session: @session) }

      mcp_post mcp_modern_body("tools/call", name: "get_athlete", arguments: {}), session: @session,
               headers: { "Mcp-Method" => "tools/call", "Mcp-Name" => "get_athlete" }
    end

    assert_response :too_many_requests
    assert_equal "60", response.headers["Retry-After"]
    assert_equal "2.0", response.parsed_body["jsonrpc"]
    assert_equal 1, response.parsed_body["id"]
    assert_match(/rate limit/i, response.parsed_body.dig("error", "message"))
  end

  test "the rate limit is per session" do
    with_counting_rate_limit_store do
      120.times { mcp_call("get_athlete", session: @session) }

      mcp_call("get_athlete", session: sessions(:assistant_write))
    end
  end

  private
    def write_probe_tool
      Class.new(Mcp::Tool) do
        tool_name "write_probe"
        description "Writes nothing."
        required_scope "planned_routes:write"
        output_schema type: "object", properties: { written: { type: "boolean" } }, required: %w[written], additionalProperties: false

        def self.call(server_context:)
          result(written: true)
        end
      end
    end

    def with_tools(*tools)
      original = Mcp::Server.tools
      Mcp::Server.tools = tools
      yield
    ensure
      Mcp::Server.tools = original
    end

    # The test cache is a null store, which never counts; give rate_limit a real counter.
    def with_counting_rate_limit_store
      store = McpController.cache_store
      counts = Hash.new(0)
      store.define_singleton_method(:increment) { |key, amount = 1, **| counts[key] += amount }
      yield
    ensure
      store.singleton_class.send(:remove_method, :increment)
    end
end
