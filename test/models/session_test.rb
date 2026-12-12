require "test_helper"

class SessionTest < ActiveSupport::TestCase
  setup do
    @assistant = users(:one).sessions.create!(
      kind: :assistant,
      oauth_client_id: "https://claude.ai/oauth/mcp-client.json",
      client_name: "Claude",
      scopes: %w[read planned_routes:write]
    )
  end

  test "kind defaults to browser" do
    assert_predicate users(:one).sessions.create!, :browser?
  end

  test "an assistant session requires a user" do
    assert_not Session.new(kind: :assistant).valid?
  end

  test "an assistant session keeps its scopes" do
    assert_equal %w[read planned_routes:write], @assistant.reload.scopes
  end

  test "an assistant session refuses an unknown scope" do
    @assistant.scopes = %w[read admin]

    assert_not @assistant.valid?
  end

  test "an access token resolves its session" do
    tokens = @assistant.assistant_tokens

    assert_equal @assistant, Session.find_by_assistant_access_token(tokens[:access_token])
    assert_equal @assistant, Session.find_by_assistant_refresh_token(tokens[:refresh_token])
  end

  test "an access token stops working after an hour" do
    tokens = @assistant.assistant_tokens

    travel 1.hour + 1.second do
      assert_nil Session.find_by_assistant_access_token(tokens[:access_token])
      assert_equal @assistant, Session.find_by_assistant_refresh_token(tokens[:refresh_token])
    end
  end

  test "rotating invalidates the old access and refresh tokens and returns a working pair" do
    old = @assistant.assistant_tokens

    new = Session.find_by_assistant_refresh_token(old[:refresh_token]).rotate_assistant_tokens!

    assert_nil Session.find_by_assistant_access_token(old[:access_token])
    assert_nil Session.find_by_assistant_refresh_token(old[:refresh_token])
    assert_equal @assistant, Session.find_by_assistant_access_token(new[:access_token])
    assert_equal @assistant, Session.find_by_assistant_refresh_token(new[:refresh_token])
  end

  test "a refresh token can be rotated only once" do
    refresh_token = @assistant.assistant_tokens[:refresh_token]
    first = Session.find_by_assistant_refresh_token(refresh_token)
    second = Session.find_by_assistant_refresh_token(refresh_token)

    assert first.rotate_assistant_tokens!
    assert_nil second.rotate_assistant_tokens!
  end

  test "a destroyed session's tokens fail" do
    tokens = @assistant.assistant_tokens
    @assistant.destroy

    assert_nil Session.find_by_assistant_access_token(tokens[:access_token])
    assert_nil Session.find_by_assistant_refresh_token(tokens[:refresh_token])
  end

  test "native and service-account tokens don't resolve as assistant tokens" do
    native = users(:one).sessions.create!.generate_token_for(:native_api)
    service_account = Session.create!(kind: :service_account).generate_token_for(:service_account_api)

    [ native, service_account ].each do |token|
      assert_nil Session.find_by_assistant_access_token(token)
      assert_nil Session.find_by_assistant_refresh_token(token)
    end
  end

  test "assistant-purpose tokens minted for other kinds don't resolve" do
    [ users(:one).sessions.create!, Session.create!(kind: :service_account) ].each do |session|
      tokens = session.assistant_tokens

      assert_nil Session.find_by_assistant_access_token(tokens[:access_token])
      assert_nil Session.find_by_assistant_refresh_token(tokens[:refresh_token])
    end
  end

  test "assistant tokens don't resolve as native or service-account tokens" do
    @assistant.assistant_tokens.each_value do |token|
      assert_nil Session.find_by_native_api_token(token)
      assert_nil Session.find_by_token_for(:service_account_api, token)
    end
  end

  test "a native token minted for an assistant session doesn't resolve" do
    assert_nil Session.find_by_native_api_token(@assistant.generate_token_for(:native_api))
  end
end
