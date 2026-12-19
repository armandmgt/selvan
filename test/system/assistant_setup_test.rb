require "application_system_test_case"

class AssistantSetupTest < ApplicationSystemTestCase
  test "a rider reaches the help page from Réglages and sees the connector URL" do
    login(users(:one))
    visit user_path

    within("#profile-sessions") { click_on "Connecter un assistant" }

    assert_selector "h1", text: "Connecter un assistant"
    mcp_url = "#{Capybara.current_session.server.base_url}/mcp"
    assert_selector "input[readonly][aria-label='Adresse du connecteur Selvan'][value='#{mcp_url}']"
    assert_selector "input[readonly][aria-label='Commande Claude Code'][value='claude mcp add --transport http selvan #{mcp_url}']"
  end
end
