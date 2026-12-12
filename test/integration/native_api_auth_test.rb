require "test_helper"

# Native screens authenticate JSON with a bearer signed for the same Session row as the
# webview cookie (ADR 0008, issue #58).
class NativeApiAuthTest < ActionDispatch::IntegrationTest
  golden_clock

  # Stands in for the real JSON endpoints, which arrive in later issues.
  class ProbesController < ApplicationController
    def show
      respond_to do |format|
        format.json { render json: { user_id: Current.user.id } }
        format.html { render plain: "html #{Current.user.id}" }
      end
    end

    def write
      respond_to do |format|
        format.json { render json: { ok: true } }
        format.html { render plain: "ok" }
      end
    end
  end

  setup { @user = users(:one) }

  # Bearer on JSON

  test "a bearer on JSON is authenticated" do
    with_probe_routes do
      get "/probe.json", headers: bearer_for(@user)

      assert_response :success
      assert_equal @user.id, response.parsed_body["user_id"]
    end
  end

  test "a bad bearer on JSON is a 401 with no cookie fallback" do
    with_probe_routes do
      login(@user)
      get "/probe.json", headers: { "Authorization" => "Bearer nope" }

      assert_response :unauthorized
      assert_equal "unauthenticated", response.parsed_body.dig("error", "code")
    end
  end

  test "JSON with no credentials is a 401 envelope without Location or return_to" do
    with_probe_routes do
      get "/probe.json"

      assert_response :unauthorized
      assert_nil response.headers["Location"]
      assert_equal "Bearer", response.headers["WWW-Authenticate"]
      assert_golden "error_unauthenticated"
      assert_nil session[:return_to_after_authenticating]
    end
  end

  test "JSON without a bearer uses the cookie" do
    with_probe_routes do
      login(@user)
      get "/probe.json"

      assert_response :success
    end
  end

  test "HTML redirects to sign-in and ignores a bearer" do
    with_probe_routes do
      get "/probe"
      assert_redirected_to "/session/new"

      get "/probe", headers: bearer_for(@user)
      assert_redirected_to "/session/new"
    end
  end

  test "HTML uses the cookie even when a bad bearer is sent" do
    with_probe_routes do
      login(@user)
      get "/probe", headers: { "Authorization" => "Bearer nope" }

      assert_response :success
    end
  end

  # Revocation

  test "a token stops working once its session is destroyed" do
    with_probe_routes do
      session = @user.sessions.create!
      get "/probe.json", headers: bearer_for(session)
      assert_response :success

      session.destroy
      get "/probe.json", headers: bearer_for(session)
      assert_response :unauthorized
    end
  end

  test "a token stops working after a password reset" do
    with_probe_routes do
      headers = bearer_for(@user)
      patch "/passwords/#{@user.password_reset_token}", params: { password: "newpass", password_confirmation: "newpass" }

      get "/probe.json", headers: headers
      assert_response :unauthorized
    end
  end

  test "a token stops working after the user is deleted" do
    with_probe_routes do
      headers = bearer_for(@user)
      @user.destroy

      get "/probe.json", headers: headers
      assert_response :unauthorized
    end
  end

  # Purposes stay separate

  test "a service-account token is refused on native routes" do
    with_probe_routes do
      token = Session.create!(kind: :service_account).generate_token_for(:service_account_api)
      get "/probe.json", headers: { "Authorization" => "Bearer #{token}" }

      assert_response :unauthorized
    end
  end

  test "a native token is refused for a service-account session" do
    with_probe_routes do
      get "/probe.json", headers: bearer_for(Session.create!(kind: :service_account))

      assert_response :unauthorized
    end
  end

  test "a native token is refused on admin routes, even for an admin" do
    @user.update_columns(admin: true)
    get admin_users_path(format: :json), headers: bearer_for(@user)

    assert_response :unauthorized
  end

  test "a service-account token still works on admin routes" do
    token = Session.create!(kind: :service_account).generate_token_for(:service_account_api)
    get admin_users_path, headers: { "Authorization" => "Bearer #{token}" }

    assert_response :success
  end

  # CSRF

  test "CSRF is skipped only with a resolved token" do
    with_probe_routes do
      with_forgery_protection do
        post "/probe.json", headers: bearer_for(@user)
        assert_response :success

        # An unresolved bearer exempts nothing, so CSRF rejects it before authentication does.
        post "/probe.json", headers: { "Authorization" => "Bearer junk" }
        assert_response :unprocessable_content
      end
    end
  end

  test "a cookie session without a bearer is still CSRF-protected" do
    with_probe_routes do
      login(@user)
      with_forgery_protection do
        post "/probe.json"
        assert_response :unprocessable_content
      end
    end
  end

  test "a bearer on HTML does not skip CSRF" do
    with_probe_routes do
      login(@user)
      with_forgery_protection do
        post "/probe", headers: bearer_for(@user)
        assert_response :unprocessable_content
      end
    end
  end

  # Exchange

  test "the exchange trades the cookie for a token and the user" do
    login(@user)
    get session_path(format: :json)

    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    body = response.parsed_body
    assert_equal @user.sessions.browser.sole, Session.find_by_native_api_token(body["token"])
    assert_equal({ "id" => @user.id, "email_address" => @user.email_address }, body["user"])
  end

  test "the exchange golden file" do
    login(@user)
    get session_path(format: :json)

    assert_golden "session_show", response.parsed_body.merge("token" => "<token>")
  end

  test "the exchange without credentials is a 401" do
    get session_path(format: :json)

    assert_response :unauthorized
  end

  test "the exchange refuses a bearer caller" do
    login(@user)
    get session_path(format: :json), headers: bearer_for(@user)

    assert_response :forbidden
    assert_equal "forbidden", response.parsed_body.dig("error", "code")
  end

  test "the exchange is rate limited" do
    login(@user)
    with_counting_rate_limit_store { 11.times { get session_path(format: :json) } }

    assert_response :too_many_requests
    assert_equal "rate_limited", response.parsed_body.dig("error", "code")
  end

  private
    def with_probe_routes(&)
      with_routing do |set|
        set.draw do
          root "activity_feeds#index"
          resource :session, only: %i[ show new create destroy ]
          resources :passwords, param: :token
          scope module: "native_api_auth_test" do
            get "probe", to: "probes#show"
            post "probe", to: "probes#write"
          end
        end
        yield
      end
    end

    # The test cache is a null store, which never counts; give rate_limit a real counter.
    def with_counting_rate_limit_store
      store = SessionsController.cache_store
      counts = Hash.new(0)
      store.define_singleton_method(:increment) { |key, amount = 1, **| counts[key] += amount }
      yield
    ensure
      store.singleton_class.send(:remove_method, :increment)
    end

    def with_forgery_protection
      original = ActionController::Base.allow_forgery_protection
      ActionController::Base.allow_forgery_protection = true
      yield
    ensure
      ActionController::Base.allow_forgery_protection = original
    end
end
