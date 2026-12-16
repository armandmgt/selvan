require "test_helper"

class Users::SessionsControllerTest < ActionDispatch::IntegrationTest
  FIREFOX_MACOS = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:133.0) Gecko/20100101 Firefox/133.0"
  IOS_WEBVIEW = "Selvan iOS; Hotwire Native iOS; Turbo Native iOS; bridge-components: [form menu]; " \
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"
  ANDROID_WEBVIEW = "Selvan Android; Hotwire Native Android; Turbo Native Android; bridge-components: [form menu]; " \
                    "Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36"

  setup do
    @user = users(:one)
    @assistant = sessions(:assistant_read)
  end

  test "Réglages lists devices and connected assistants in two groups" do
    firefox = @user.sessions.create!(user_agent: FIREFOX_MACOS, last_used_at: 2.days.ago)
    ios = @user.sessions.create!(user_agent: IOS_WEBVIEW)
    android = @user.sessions.create!(user_agent: ANDROID_WEBVIEW)
    login(@user)

    get user_path

    assert_select "#devices" do
      assert_select "##{dom_id(firefox)}", text: /Firefox · macOS.*Dernière utilisation : il y a 2 jours/m
      assert_select "##{dom_id(ios)}", text: /App iOS/
      assert_select "##{dom_id(android)}", text: /App Android/
      assert_select "##{dom_id(@assistant)}", count: 0
    end
    assert_select "#assistants" do
      assert_select "##{dom_id(@assistant)}", text: /Assistant de test/
      assert_select "##{dom_id(firefox)}", count: 0
    end
    assert_select "#profile-sessions", text: /Assistants connectés/
    assert_no_match(/connexion/i, css_select("#profile-sessions").text)
  end

  test "a native API user agent is labelled as its app" do
    session = @user.sessions.create!(user_agent: "Selvan-iOS/42")
    login(@user)

    get user_path

    assert_select "##{dom_id(session)}", text: /App iOS/
  end

  test "no IP address is shown" do
    @user.sessions.create!(user_agent: FIREFOX_MACOS, ip_address: "203.0.113.7")
    login(@user)

    get user_path

    assert_no_match "203.0.113.7", css_select("#profile-sessions").text
  end

  test "service-account sessions are never listed" do
    service_account = Session.create!(kind: :service_account, user: @user)
    login(@user)

    get user_path

    assert_select "##{dom_id(service_account)}", count: 0
  end

  test "the current session is marked Cet appareil and has no Révoquer" do
    login(@user)
    current = @user.sessions.browser.order(:created_at).last

    get user_path

    assert_select "##{dom_id(current)}", text: /Cet appareil/
    assert_select "##{dom_id(current)} form[action=?]", user_session_path(current), count: 0
    assert_select "##{dom_id(@assistant)} form[action=?]", user_session_path(@assistant)
  end

  test "Assistants connectés shows an empty state" do
    Session.assistant.delete_all
    login(@user)

    get user_path

    assert_select "#assistants", text: /Aucun assistant connecté\./
  end

  test "Révoquer destroys the session and its assistant token stops working" do
    bearer = mcp_bearer_for(@assistant)
    login(@user)

    assert_difference -> { Session.count }, -1 do
      delete user_session_path(@assistant)
    end
    assert_redirected_to user_path

    mcp_post mcp_modern_body("tools/call", name: "get_athlete", arguments: {}), headers: bearer
    assert_response :unauthorized
  end

  test "Révoquer answers a Turbo Stream that refreshes the section" do
    other = @user.sessions.create!(user_agent: FIREFOX_MACOS)
    login(@user)

    delete user_session_path(other), as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[action=replace][target=profile-sessions]"
    assert_not Session.exists?(other.id)
  end

  test "a rider can't revoke another rider's session" do
    others = users(:two).sessions.create!(user_agent: FIREFOX_MACOS)
    login(@user)

    assert_no_difference -> { Session.count } do
      delete user_session_path(others)
    end
    assert_response :not_found
  end

  test "Révoquer can't target the current session" do
    login(@user)
    current = @user.sessions.browser.order(:created_at).last

    delete user_session_path(current)

    assert_response :not_found
    assert Session.exists?(current.id)
  end

  test "Révoquer can't target a service account" do
    service_account = Session.create!(kind: :service_account, user: @user)
    login(@user)

    delete user_session_path(service_account)

    assert_response :not_found
  end
end
