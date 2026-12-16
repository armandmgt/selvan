require "test_helper"

# Selvan as the authorization server for /mcp (ADR 0011): an assistant identified by its CIMD
# client_id gets a code through the rider's consent, then trades it for tokens.
class OauthFlowTest < ActionDispatch::IntegrationTest
  CLIENT_ID = "https://assistant.example/oauth/client.json"
  REDIRECT_URI = "https://assistant.example/callback"
  RESOURCE = "https://www.example.com/mcp"
  ISSUER = "https://www.example.com"
  VERIFIER = "dBjftJeZ4CVP-mJ92K9oNnKZBKmSwSyPVWmxVSvR0Q8x"

  setup do
    @user = users(:one)
    stub_client_dns
    stub_client_metadata(CLIENT_ID, redirect_uris: [ REDIRECT_URI, "http://localhost/callback" ])
  end

  teardown { restore_client_dns }

  test "the authorization server metadata" do
    get "/.well-known/oauth-authorization-server"

    assert_response :success
    metadata = response.parsed_body
    assert_equal ISSUER, metadata["issuer"]
    assert_equal "#{ISSUER}/authorize", metadata["authorization_endpoint"]
    assert_equal "#{ISSUER}/token", metadata["token_endpoint"]
    assert_equal "#{ISSUER}/revoke", metadata["revocation_endpoint"]
    assert_equal [ "S256" ], metadata["code_challenge_methods_supported"]
    assert_equal true, metadata["client_id_metadata_document_supported"]
    assert_equal [ "none" ], metadata["token_endpoint_auth_methods_supported"]
    assert_equal %w[read planned_routes:write], metadata["scopes_supported"]
    assert_equal true, metadata["authorization_response_iss_parameter_supported"]
    assert_equal [ "code" ], metadata["response_types_supported"]
    assert_equal %w[authorization_code refresh_token], metadata["grant_types_supported"]
  end

  test "the protected-resource metadata points at this authorization server" do
    get "/.well-known/oauth-protected-resource/mcp"
    get "/.well-known/oauth-authorization-server"

    assert_equal ISSUER, response.parsed_body["issuer"]
  end

  test "the consent page names the client, its CIMD host and the redirect host" do
    login(@user)
    get authorize_path(authorize_params(scope: "read planned_routes:write"))

    assert_response :success
    assert_select "h1", /Assistant de test/
    assert_select "*", /assistant\.example/
    assert_select "li", "Lire vos activités, votre forme, votre matériel et vos itinéraires"
    assert_select "input[type=checkbox][name=planned_routes_write][checked]"
    assert_select "label", /Créer et modifier vos itinéraires/
    assert_select "button[name=decision][value=allow]", "Autoriser"
    assert_select "button[name=decision][value=deny]", "Refuser"
  end

  test "the write checkbox is only offered when planned_routes:write is requested" do
    login(@user)
    get authorize_path(authorize_params(scope: "read"))

    assert_response :success
    assert_select "input[name=planned_routes_write]", count: 0
  end

  test "the full code flow, then refresh rotation" do
    login(@user)
    code = authorize!(scope: "read planned_routes:write", state: "xyz")
    session = Session.assistant.last
    assert_equal @user, session.user
    assert_equal CLIENT_ID, session.oauth_client_id
    assert_equal "Assistant de test", session.client_name
    assert_equal %w[read planned_routes:write], session.scopes

    exchange_code(code)
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    tokens = response.parsed_body
    assert_equal "Bearer", tokens["token_type"]
    assert_equal 3600, tokens["expires_in"]
    assert_equal "read planned_routes:write", tokens["scope"]

    assert_get_athlete tokens["access_token"]

    refresh(tokens["refresh_token"])
    assert_response :success
    rotated = response.parsed_body
    assert_not_equal tokens["refresh_token"], rotated["refresh_token"]
    assert_equal "read planned_routes:write", rotated["scope"]
    assert_get_athlete rotated["access_token"]

    refresh(tokens["refresh_token"])
    assert_oauth_error "invalid_grant"

    mcp_post mcp_modern_body("tools/list"), headers: { "Mcp-Method" => "tools/list", "Authorization" => "Bearer #{tokens["access_token"]}" }
    assert_response :unauthorized
  end

  test "each consent creates a new Assistant connecté" do
    login(@user)

    assert_difference -> { @user.sessions.assistant.count }, 2 do
      2.times { authorize! }
    end
  end

  test "the redirect carries state and iss" do
    login(@user)
    get authorize_path(authorize_params(state: "abc"))
    post authorize_path, params: consent_params(state: "abc", decision: "allow")

    params = redirect_params
    assert params["code"].present?
    assert_equal "abc", params["state"]
    assert_equal ISSUER, params["iss"]
    assert response.location.start_with?("#{REDIRECT_URI}?")
  end

  test "unticking the write box grants read only" do
    login(@user)
    code = authorize!(scope: "read planned_routes:write", planned_routes_write: "0")

    exchange_code(code)
    assert_equal "read", response.parsed_body["scope"]
    assert_equal %w[read], Session.assistant.last.scopes
  end

  test "Refuser redirects with access_denied and creates nothing" do
    login(@user)

    assert_no_difference -> { Session.assistant.count } do
      post authorize_path, params: consent_params(state: "abc", decision: "deny")
    end
    params = redirect_params
    assert_equal "access_denied", params["error"]
    assert_equal "abc", params["state"]
    assert_equal ISSUER, params["iss"]
    assert_nil params["code"]
  end

  test "a bad PKCE verifier fails" do
    login(@user)
    code = authorize!

    exchange_code(code, code_verifier: "#{VERIFIER}-wrong")
    assert_oauth_error "invalid_grant"
  end

  test "a reused code fails" do
    login(@user)
    code = authorize!
    exchange_code(code)
    assert_response :success

    exchange_code(code)
    assert_oauth_error "invalid_grant"
  end

  test "an expired code fails" do
    login(@user)
    code = authorize!

    travel 2.minutes do
      exchange_code(code)
    end
    assert_oauth_error "invalid_grant"
  end

  test "a code exchanged with another redirect_uri or client_id fails" do
    login(@user)
    code = authorize!

    exchange_code(code, redirect_uri: "https://assistant.example/other")
    assert_oauth_error "invalid_grant"

    exchange_code(code, client_id: "https://other.example/client.json")
    assert_oauth_error "invalid_grant"
  end

  test "a code exchanged for another resource fails" do
    login(@user)
    code = authorize!

    exchange_code(code, resource: "https://elsewhere.example/mcp")
    assert_oauth_error "invalid_target"
  end

  test "a wrong redirect_uri renders an error page instead of redirecting" do
    login(@user)
    get authorize_path(authorize_params(redirect_uri: "https://evil.example/callback"))

    assert_response :bad_request
    assert_nil response.location
    assert_select "*", /redirection/
  end

  test "an unusable client renders an error page instead of redirecting" do
    login(@user)
    stub_request(:get, CLIENT_ID).to_timeout

    get authorize_path(authorize_params)
    assert_response :bad_request
    assert_nil response.location

    post authorize_path, params: consent_params(decision: "allow")
    assert_response :bad_request
    assert_nil response.location
  end

  test "a wrong resource is redirected back as invalid_target" do
    login(@user)
    get authorize_path(authorize_params(resource: "https://elsewhere.example/mcp", state: "s"))

    assert_equal "invalid_target", redirect_params["error"]
    assert_equal "s", redirect_params["state"]
    assert_equal ISSUER, redirect_params["iss"]
  end

  test "a missing or plain code challenge is redirected back as invalid_request" do
    login(@user)

    get authorize_path(authorize_params(code_challenge: nil))
    assert_equal "invalid_request", redirect_params["error"]

    get authorize_path(authorize_params(code_challenge_method: "plain"))
    assert_equal "invalid_request", redirect_params["error"]
  end

  test "another response_type is redirected back as unsupported_response_type" do
    login(@user)
    get authorize_path(authorize_params(response_type: "token"))

    assert_equal "unsupported_response_type", redirect_params["error"]
  end

  test "an unknown scope is redirected back as invalid_scope" do
    login(@user)
    get authorize_path(authorize_params(scope: "read admin"))

    assert_equal "invalid_scope", redirect_params["error"]
  end

  test "a consent post re-validates the request" do
    login(@user)

    assert_no_difference -> { Session.count } do
      post authorize_path, params: consent_params(decision: "allow", resource: "https://elsewhere.example/mcp")
    end
    assert_equal "invalid_target", redirect_params["error"]
  end

  test "a loopback redirect URI is accepted on any port" do
    login(@user)
    redirect_uri = "http://localhost:51234/callback"

    code = authorize!(redirect_uri: redirect_uri)
    assert response.location.start_with?("#{redirect_uri}?")

    exchange_code(code, redirect_uri: redirect_uri)
    assert_response :success
  end

  test "a signed-out rider signs in, then comes back to the consent page" do
    get authorize_path(authorize_params)
    assert_redirected_to new_session_path

    login(@user)
    assert_redirected_to authorize_url(authorize_params)
  end

  test "revoke destroys the Assistant connecté" do
    login(@user)
    exchange_code(authorize!)
    tokens = response.parsed_body

    assert_difference -> { Session.assistant.count }, -1 do
      post revoke_path, params: { token: tokens["refresh_token"], client_id: CLIENT_ID }
    end
    assert_response :success

    refresh(tokens["refresh_token"])
    assert_oauth_error "invalid_grant"
  end

  test "revoke accepts the access token, and an unknown token is still a 200" do
    login(@user)
    exchange_code(authorize!)
    access_token = response.parsed_body["access_token"]

    assert_difference -> { Session.assistant.count }, -1 do
      post revoke_path, params: { token: access_token, token_type_hint: "access_token" }
    end
    assert_response :success

    post revoke_path, params: { token: "nope" }
    assert_response :success
  end

  test "revoke leaves another client's token alone" do
    session = sessions(:assistant_read)

    assert_no_difference -> { Session.count } do
      post revoke_path, params: { token: session.generate_token_for(:assistant_refresh), client_id: "https://other.example/client.json" }
    end
    assert_response :success
  end

  test "a refresh from another client fails" do
    refresh(sessions(:assistant_read).generate_token_for(:assistant_refresh), client_id: "https://other.example/client.json")

    assert_oauth_error "invalid_grant"
  end

  test "an unknown grant type fails" do
    post token_path, params: { grant_type: "password", client_id: CLIENT_ID }

    assert_oauth_error "unsupported_grant_type"
  end

  test "a token request missing parameters fails" do
    post token_path, params: { grant_type: "authorization_code", client_id: CLIENT_ID }

    assert_oauth_error "invalid_request"
  end

  test "a password reset revokes assistants" do
    assistant = sessions(:assistant_read)

    put password_path(@user.password_reset_token), params: { password: "new", password_confirmation: "new" }

    assert_not Session.exists?(assistant.id)
  end

  test "deleting the account revokes assistants" do
    assistant = sessions(:assistant_read)
    login(@user)

    delete user_path

    assert_not Session.exists?(assistant.id)
  end

  test "web sign-out keeps assistants" do
    assistant = sessions(:assistant_read)
    login(@user)

    delete session_path

    assert Session.exists?(assistant.id)
  end

  test "authorize is rate limited per IP" do
    login(@user)

    with_counting_rate_limit_store do
      10.times { get authorize_path(authorize_params) }
      assert_response :success

      get authorize_path(authorize_params)
    end
    assert_response :too_many_requests
  end

  test "token is rate limited per IP" do
    with_counting_rate_limit_store do
      11.times { post token_path, params: { grant_type: "refresh_token", refresh_token: "nope", client_id: CLIENT_ID } }
    end

    assert_oauth_error "temporarily_unavailable", status: :too_many_requests
  end

  test "revoke is rate limited per IP" do
    with_counting_rate_limit_store do
      11.times { post revoke_path, params: { token: "nope" } }
    end

    assert_response :too_many_requests
  end

  private
    def authorize_params(**overrides)
      { response_type: "code", client_id: CLIENT_ID, redirect_uri: REDIRECT_URI, code_challenge: pkce_challenge(VERIFIER),
        code_challenge_method: "S256", scope: "read", resource: RESOURCE, state: "state" }.merge(overrides).compact
    end

    def consent_params(decision:, planned_routes_write: "1", **overrides)
      authorize_params(**overrides).merge(decision: decision, planned_routes_write: planned_routes_write)
    end

    # Through the consent page, as a rider would; returns the code from the redirect.
    def authorize!(planned_routes_write: "1", **overrides)
      get authorize_path(authorize_params(**overrides))
      assert_response :success
      post authorize_path, params: consent_params(decision: "allow", planned_routes_write: planned_routes_write, **overrides)
      assert_response :redirect
      redirect_params.fetch("code")
    end

    def exchange_code(code, **overrides)
      post token_path, params: { grant_type: "authorization_code", code: code, redirect_uri: REDIRECT_URI, client_id: CLIENT_ID,
                                 code_verifier: VERIFIER, resource: RESOURCE }.merge(overrides)
    end

    def refresh(refresh_token, client_id: CLIENT_ID)
      post token_path, params: { grant_type: "refresh_token", refresh_token: refresh_token, client_id: client_id, resource: RESOURCE }
    end

    def redirect_params
      Rack::Utils.parse_query(URI(response.location).query)
    end

    def assert_oauth_error(error, status: :bad_request)
      assert_response status
      assert_equal error, response.parsed_body["error"]
      assert_equal "no-store", response.headers["Cache-Control"]
    end

    def assert_get_athlete(access_token)
      mcp_post mcp_modern_body("tools/call", name: "get_athlete", arguments: {}),
               headers: { "Mcp-Method" => "tools/call", "Mcp-Name" => "get_athlete", "Authorization" => "Bearer #{access_token}" }

      assert_response :success
      assert_equal false, response.parsed_body.dig("result", "isError")
    end

    # The test cache is a null store, which never counts; give rate_limit a real counter.
    def with_counting_rate_limit_store
      store = ActionController::Base.cache_store
      counts = Hash.new(0)
      store.define_singleton_method(:increment) { |key, amount = 1, **| counts[key] += amount }
      yield
    ensure
      store.singleton_class.send(:remove_method, :increment)
    end
end
