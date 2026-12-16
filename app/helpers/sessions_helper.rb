module SessionsHelper
  NATIVE_WEBVIEW = /\bHotwire Native (iOS|Android)\b/

  def session_label(session)
    return session.client_name if session.assistant?

    if (platform = native_platform(session.user_agent))
      "App #{platform}"
    else
      browser = Browser.new(session.user_agent.to_s)
      return "Navigateur inconnu" unless browser.known?

      [ browser.name, (browser.platform.name unless browser.platform.unknown?) ].compact.join(" · ")
    end
  end

  private
    # The webview signs in, so a native app's session carries the Hotwire Native user agent;
    # NativeClient covers the `Selvan-<platform>/<build>` form its API client sends.
    def native_platform(user_agent)
      NativeClient.from_user_agent(user_agent)&.platform&.then { it == :ios ? "iOS" : "Android" } ||
        user_agent.to_s[NATIVE_WEBVIEW, 1]
    end
end
