# The native app behind a request, read from its `Selvan-iOS/<build>` or
# `Selvan-Android/<build>` User-Agent. Webviews and browsers aren't one.
class NativeClient < Data.define(:platform, :build)
  # Builds below these get a 426 `upgrade_required` on JSON (ADR 0008). Raise
  # one only once every build that reads a removed field or endpoint is past it.
  # The same minimum retires old path configurations (ADR 0007).
  MINIMUM_NATIVE_BUILD = { ios: 1, android: 1 }.freeze

  USER_AGENT = %r{\bSelvan-(iOS|Android)/(\d+)\b}

  def self.from_user_agent(user_agent)
    match = USER_AGENT.match(user_agent.to_s) or return
    new(platform: match[1].downcase.to_sym, build: match[2].to_i)
  end

  def outdated?
    build < MINIMUM_NATIVE_BUILD.fetch(platform)
  end
end
