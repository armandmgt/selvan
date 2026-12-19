require "test_helper"

class Users::AssistantSetupsControllerTest < ActionDispatch::IntegrationTest
  setup do
    login(users(:one))
  end

  test "shows the request host's connector URL and the Claude Code command" do
    host! "selvan.example.org"
    https!
    login(users(:one))

    get user_assistant_setup_path

    assert_response :success
    assert_select "h1", "Connecter un assistant"
    assert_select "input[readonly][value=?]", "https://selvan.example.org/mcp"
    assert_select "input[readonly][value=?]", "claude mcp add --transport http selvan https://selvan.example.org/mcp"
    assert_select "h2", "Exemples de demandes"
  end

  test "is linked from the Assistants connectés group in Réglages, with or without assistants" do
    get user_path
    assert_select "#profile-sessions a[href=?]", user_assistant_setup_path

    users(:one).sessions.assistant.destroy_all
    get user_path
    assert_select "#profile-sessions a[href=?]", user_assistant_setup_path
  end

  test "requires a signed-in rider" do
    delete session_path
    get user_assistant_setup_path
    assert_redirected_to new_session_path
  end
end
