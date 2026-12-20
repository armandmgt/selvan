class ConfigurationsController < ApplicationController
  # Native apps fetch their path configuration before the user logs in.
  allow_unauthenticated_access
  skip_forgery_protection

  # Forms present modally; everything else pushes onto the native nav stack.
  MODAL_PATTERNS = [ "/new$", "/edit$" ].freeze

  # Map configuration for the native recording screen's MapLibre map. The native
  # shells read this from `pathConfiguration.settings` at launch (no webview, so
  # they can't get it over the Strada bridge). `map_style_url` is the same MapTiler
  # streets style the web uses (see map_helpers.js `styleUrl`), so the native
  # basemap matches the web; `map_accent` is the app's `--color-primary` (orange),
  # used for the live route trace + distance hero.
  #
  # Flat string keys (not a nested object): Hotwire Native Android types
  # `settings` as Map<String,String>, so nested objects wouldn't survive there.
  #
  # NOTE: this endpoint is `allow_unauthenticated_access`, so the key here is
  # publicly fetchable. Prefer a dedicated, usage-capped MapTiler key for native.
  def self.map_settings
    key = Rails.application.credentials.maptiler_api_key
    {
      map_style_url: "https://api.maptiler.com/maps/streets/style.json?key=#{key}",
      # The browser-resolved sRGB of the web theme's `--color-primary`
      # (oklch(76% 0.188 70.08)) — so the native trace/accent matches the webviews.
      map_accent: "#f69900"
    }
  end

  # Cross-tab routing. Each bottom tab owns a section of the app, but Hotwire
  # Native pushes a tapped link onto whichever tab's stack it was tapped from —
  # so an activity opened from the dashboard feed would land in the dashboard
  # stack, duplicating what the Activités tab already owns. These rules tag each
  # section with the tab that owns it; the native shells' NavigatorDelegate
  # (iOS) / TabRouteDecisionHandler (Android) key off the `tab` property to
  # switch tabs and route there instead. Declaring the mapping here keeps it a
  # single source of truth shared by both platforms. `tab` names are aligned
  # with the tabs' order in each shell's MainTabs. Only affects `default`
  # context — modals (MODAL_PATTERNS) present over the current tab regardless.
  TAB_RULES = [
    { patterns: [ "^/$" ], properties: { tab: "dashboard" } },
    { patterns: [ "^/activities(/|$)" ], properties: { tab: "activities" } },
    { patterns: [ "^/planned_routes(/|$)" ], properties: { tab: "planned_routes" } }
  ].freeze

  # Every page a signed-out user can reach. In the login screen, the native
  # shells treat a proposal to any other page as "the user is now signed in":
  # they swap the cookie for a token and switch to the tabs instead of
  # rendering that page behind the login screen.
  UNAUTHENTICATED_PATTERNS = [
    "^/session/new(\\?|$)",
    "^/users/new(\\?|$)",
    "^/passwords(/|\\?|$)",
    "^/email_verification(\\?|$)",
    "^/privacy(\\?|$)",
    "^/support(\\?|$)",
    "^/a/",
    "^/r/"
  ].freeze

  # Full-screen maps: a downward drag pans the map, it must not reload the page.
  MAP_PATTERNS = [ "^/heatmap(\\?|$)" ].freeze

  # URLs a build shows as a native screen (ADR 0007). Each version is frozen
  # once shipped: a build that adds native screens fetches the next version, so
  # older builds keep the web pages they know how to show.
  NATIVE_ACTIVITIES_LIST = [ "^/activities$" ].freeze
  NATIVE_ACTIVITY_DETAIL = [ "^/activities/\\d+$" ].freeze
  NATIVE_PLANNER = [ "^/planned_routes/new(\\?|$)", "^/planned_routes/\\d+/edit(\\?|$)" ].freeze
  NATIVE_DASHBOARD = [ "^/$" ].freeze

  IOS_ACTIVITIES_LIST = { patterns: NATIVE_ACTIVITIES_LIST, properties: { view_controller: "activities_list" } }.freeze
  ANDROID_ACTIVITIES_LIST = {
    patterns: NATIVE_ACTIVITIES_LIST,
    properties: { uri: "hotwire://fragment/activities_list", pull_to_refresh_enabled: false }
  }.freeze
  IOS_ACTIVITY_DETAIL = { patterns: NATIVE_ACTIVITY_DETAIL, properties: { view_controller: "activity_detail" } }.freeze
  # The Android detail is an Activity of its own, not a fragment destination: a
  # route decision handler starts it, and `uri` keeps the web fragment for
  # anything that bypasses the handler.
  ANDROID_ACTIVITY_DETAIL = { patterns: NATIVE_ACTIVITY_DETAIL, properties: { native_screen: "activity_detail" } }.freeze
  # The planner is a full-screen modal over the tabs on both platforms. `context`
  # is explicit because MODAL_PATTERNS misses `/planned_routes/new?sport=…`.
  IOS_PLANNER = { patterns: NATIVE_PLANNER, properties: { view_controller: "planner", context: "modal" } }.freeze
  ANDROID_PLANNER = { patterns: NATIVE_PLANNER, properties: { native_screen: "planner", context: "modal" } }.freeze
  IOS_DASHBOARD = { patterns: NATIVE_DASHBOARD, properties: { view_controller: "dashboard" } }.freeze
  ANDROID_DASHBOARD = {
    patterns: NATIVE_DASHBOARD,
    properties: { uri: "hotwire://fragment/native_dashboard", pull_to_refresh_enabled: false }
  }.freeze

  def ios_v1
    render json: ios_configuration
  end

  def android_v1
    render json: android_configuration
  end

  def ios_v2
    render json: with_native_screens(ios_configuration, IOS_ACTIVITIES_LIST)
  end

  def android_v2
    render json: with_native_screens(android_configuration, ANDROID_ACTIVITIES_LIST)
  end

  def ios_v3
    render json: with_native_screens(ios_configuration, IOS_ACTIVITIES_LIST, IOS_ACTIVITY_DETAIL)
  end

  def android_v3
    render json: with_native_screens(android_configuration, ANDROID_ACTIVITIES_LIST, ANDROID_ACTIVITY_DETAIL)
  end

  def ios_v4
    render json: with_native_screens(ios_configuration, IOS_ACTIVITIES_LIST, IOS_ACTIVITY_DETAIL, IOS_PLANNER)
  end

  def android_v4
    render json: with_native_screens(android_configuration, ANDROID_ACTIVITIES_LIST, ANDROID_ACTIVITY_DETAIL, ANDROID_PLANNER)
  end

  def ios_v5
    render json: with_native_screens(ios_configuration, IOS_ACTIVITIES_LIST, IOS_ACTIVITY_DETAIL, IOS_PLANNER, IOS_DASHBOARD)
  end

  def android_v5
    render json: with_native_screens(
      android_configuration, ANDROID_ACTIVITIES_LIST, ANDROID_ACTIVITY_DETAIL, ANDROID_PLANNER, ANDROID_DASHBOARD
    )
  end

  private
    # Appended last so they win over the catch-all's web destination.
    def with_native_screens(configuration, *rules)
      configuration.merge(rules: configuration[:rules] + rules)
    end

    # Auth pages must override the MODAL_PATTERNS `/new$` match — they're
    # served at the *root* of their dedicated navigator, never as a modal on
    # top of the tab bar. The sign-out marker on /session/new tells the iOS
    # shell to swap back to the unauthenticated root when a tab-bar navigator
    # proposes a visit there.
    AUTH_OVERRIDE = {
      context: "default",
      pull_to_refresh_enabled: false,
      is_after_sign_out_path: true
    }.freeze

    def ios_configuration
      {
        settings: self.class.map_settings,
        rules: [
          { patterns: [ "/.*" ], properties: { context: "default", pull_to_refresh_enabled: true } },
          *TAB_RULES,
          { patterns: MAP_PATTERNS, properties: { pull_to_refresh_enabled: false } },
          { patterns: MODAL_PATTERNS, properties: { context: "modal", pull_to_refresh_enabled: false } },
          { patterns: [ "/session/new$", "/users/new$" ], properties: AUTH_OVERRIDE },
          { patterns: UNAUTHENTICATED_PATTERNS, properties: { unauthenticated: true } }
        ]
      }
    end

    # Android rules must route each URL to a registered fragment destination via
    # a `uri`. The catch-all sends everything to the web fragment; matching
    # properties accumulate top-down, so the modal rule only overrides context.
    def android_configuration
      {
        settings: self.class.map_settings,
        rules: [
          {
            patterns: [ ".*" ],
            properties: {
              context: "default",
              uri: "hotwire://fragment/web",
              pull_to_refresh_enabled: true
            }
          },
          *TAB_RULES,
          { patterns: MAP_PATTERNS, properties: { pull_to_refresh_enabled: false } },
          { patterns: MODAL_PATTERNS, properties: { context: "modal", pull_to_refresh_enabled: false } },
          { patterns: [ "/session/new$", "/users/new$" ], properties: AUTH_OVERRIDE },
          { patterns: UNAUTHENTICATED_PATTERNS, properties: { unauthenticated: true } }
        ]
      }
    end
end
