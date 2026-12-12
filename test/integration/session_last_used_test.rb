require "test_helper"

class SessionLastUsedTest < ActionDispatch::IntegrationTest
  setup { @user = users(:one) }

  test "a cookie request stamps last_used_at at most once an hour" do
    login(@user)
    session = @user.sessions.browser.sole
    session.update_columns(last_used_at: nil)

    get root_path
    first = session.reload.last_used_at
    assert_not_nil first

    travel 59.minutes do
      get root_path
      assert_equal first, session.reload.last_used_at
    end

    travel 61.minutes do
      get root_path
      assert_in_delta Time.current, session.reload.last_used_at, 1.second
    end
  end

  test "a native bearer request stamps last_used_at" do
    session = @user.sessions.create!

    get activities_path(format: :json), headers: bearer_for(session)

    assert_response :success
    assert_not_nil session.reload.last_used_at
  end

  test "a service-account bearer request stamps last_used_at" do
    session = Session.create!(kind: :service_account)

    get admin_users_path, headers: { "Authorization" => "Bearer #{session.generate_token_for(:service_account_api)}" }

    assert_response :success
    assert_not_nil session.reload.last_used_at
  end
end
