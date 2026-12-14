ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"
require_relative "test_helpers/session_test_helper"
require_relative "test_helpers/map_track_helper"
require_relative "test_helpers/golden_file_helper"
require_relative "test_helpers/reverse_geocode_helper"
require_relative "test_helpers/mcp_test_helper"
require_relative "test_helpers/oauth_test_helper"

# No test talks to a third party: an unstubbed request fails with its URL.
# Localhost stays open for Capybara's server and the Selenium driver.
WebMock.disable_net_connect!(allow_localhost: true)
SharePreview::Basemap.api_key = nil

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    include ReverseGeocodeHelper

    # `Authorization` header carrying a `:native_api` bearer for `user` (on a fresh Session
    # row), or for an existing Session.
    def bearer_for(user_or_session)
      session = user_or_session.is_a?(Session) ? user_or_session : user_or_session.sessions.create!
      { "Authorization" => "Bearer #{session.generate_token_for(:native_api)}" }
    end

    def login(user, password = "password")
      post session_path, params: { user: { email_address: user.email_address, password: password } }
    end
  end
end
