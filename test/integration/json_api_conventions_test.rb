require "test_helper"

# The plumbing every native JSON endpoint relies on (ADR 0008,
# docs/native-json-api.md): one error envelope, no redirects on JSON, and the
# minimum native build gate.
class JsonApiConventionsTest < ActionDispatch::IntegrationTest
  class ProbesController < ApplicationController
    allow_unauthenticated_access

    def ok
      render json: { ok: true }
    end

    def redirecting
      redirect_to root_path
    end

    def missing
      Activity.find(0)
    end

    def invalid
      record = Gear.new
      record.validate
      render_json_validation_failed(record)
    end
  end

  def with_probe_routes(&)
    with_routing do |set|
      set.draw do
        root "activity_feeds#index"
        scope module: "json_api_conventions_test" do
          get "probe/ok", to: "probes#ok"
          get "probe/redirecting", to: "probes#redirecting"
          get "probe/missing", to: "probes#missing"
          get "probe/invalid", to: "probes#invalid"
        end
      end
      yield
    end
  end

  # Error envelope

  test "another user's record is a 404 not_found envelope on JSON" do
    login(users(:one))
    get activity_path(activities(:two), format: :json)

    assert_response :not_found
    assert_equal "application/json", response.media_type
    assert_golden "error_not_found"
  end

  test "a missing record is a 404 not_found envelope on JSON" do
    with_probe_routes do
      get "/probe/missing.json"

      assert_response :not_found
      assert_equal "not_found", response.parsed_body.dig("error", "code")
    end
  end

  test "validation errors are a 422 validation_failed envelope with error keys per field" do
    with_probe_routes do
      get "/probe/invalid.json"

      assert_response :unprocessable_content
      error = response.parsed_body["error"]
      assert_equal "validation_failed", error["code"]
      assert_equal "Certaines informations ne sont pas valides.", error["message"]
      assert_includes error.dig("fields", "name"), "blank"
    end
  end

  test "a missing record on HTML keeps the plain 404" do
    login(users(:one))
    get activity_path(activities(:two))

    assert_response :not_found
    assert_not_equal "application/json", response.media_type
  end

  # No-redirect guard

  test "a JSON redirect raises in test" do
    with_probe_routes do
      error = assert_raises(ApplicationController::JsonRedirectError) { get "/probe/redirecting.json" }
      assert_match "/probe/redirecting.json", error.message
    end
  end

  test "an HTML redirect is left alone" do
    with_probe_routes do
      get "/probe/redirecting"

      assert_response :redirect
    end
  end

  test "a JSON redirect only logs when the guard is set not to raise" do
    ApplicationController.raise_on_json_redirect = false
    logged = StringIO.new
    original_logger = ActionController::Base.logger
    ActionController::Base.logger = ActiveSupport::Logger.new(logged)

    with_probe_routes do
      get "/probe/redirecting.json"

      assert_response :redirect
    end
    assert_match "JSON response redirected", logged.string
  ensure
    ActionController::Base.logger = original_logger
    ApplicationController.raise_on_json_redirect = true
  end

  # Minimum native build

  test "a build below the minimum gets 426 upgrade_required on JSON" do
    with_probe_routes do
      get "/probe/ok.json", headers: { "User-Agent" => "Selvan-iOS/#{NativeClient::MINIMUM_NATIVE_BUILD[:ios] - 1}" }

      assert_response 426
      assert_golden "error_upgrade_required"
    end
  end

  test "the minimum is checked per platform" do
    with_probe_routes do
      get "/probe/ok.json", headers: { "User-Agent" => "Selvan-Android/#{NativeClient::MINIMUM_NATIVE_BUILD[:android] - 1}" }
      assert_response 426

      get "/probe/ok.json", headers: { "User-Agent" => "Selvan-Android/#{NativeClient::MINIMUM_NATIVE_BUILD[:android]}" }
      assert_response :success
    end
  end

  test "a current build is served" do
    with_probe_routes do
      get "/probe/ok.json", headers: { "User-Agent" => "Selvan-iOS/#{NativeClient::MINIMUM_NATIVE_BUILD[:ios]} (iPhone; iOS 18.0)" }

      assert_response :success
      assert_equal({ "ok" => true }, response.parsed_body)
    end
  end

  test "the gate runs before authentication so an old build learns to update rather than sign in" do
    get activities_path(format: :json), headers: { "User-Agent" => "Selvan-iOS/0" }

    assert_response 426
  end

  test "an old build still gets HTML pages" do
    get new_session_path, headers: { "User-Agent" => "Selvan-iOS/0" }

    assert_response :success
  end

  # allow_browser

  test "allow_browser lets native User-Agents through" do
    [ "Selvan-iOS/42", "Selvan-iOS/42 (iPhone; iOS 18.0)", "Selvan-Android/42", "Selvan-Android/42 (Android 15)" ].each do |user_agent|
      get new_session_path, headers: { "User-Agent" => user_agent }
      assert_response :success, "#{user_agent} was blocked"
    end
  end

  test "allow_browser still blocks an outdated browser" do
    get new_session_path, headers: { "User-Agent" => "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:60.0) Gecko/20100101 Firefox/60.0" }

    assert_response :not_acceptable
  end
end
