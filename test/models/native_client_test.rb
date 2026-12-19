require "test_helper"

class NativeClientTest < ActiveSupport::TestCase
  test "parses the iOS and Android User-Agents" do
    ios = NativeClient.from_user_agent("Selvan-iOS/42 (iPhone; iOS 18.0)")
    assert_equal :ios, ios.platform
    assert_equal 42, ios.build

    android = NativeClient.from_user_agent("Selvan-Android/7")
    assert_equal :android, android.platform
    assert_equal 7, android.build
  end

  test "is nil for a browser, a webview without the token, or no User-Agent" do
    assert_nil NativeClient.from_user_agent("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Version/18.0 Safari/605.1.15")
    assert_nil NativeClient.from_user_agent("Hotwire Native iOS; Turbo Native iOS")
    assert_nil NativeClient.from_user_agent("Selvan-iOS/abc")
    assert_nil NativeClient.from_user_agent("Selvan-Windows/3")
    assert_nil NativeClient.from_user_agent(nil)
  end

  test "is outdated below its platform's minimum build" do
    minimum = NativeClient::MINIMUM_NATIVE_BUILD.fetch(:ios)

    assert NativeClient.new(platform: :ios, build: minimum - 1).outdated?
    assert_not NativeClient.new(platform: :ios, build: minimum).outdated?
    assert_not NativeClient.new(platform: :ios, build: minimum + 1).outdated?
  end
end
