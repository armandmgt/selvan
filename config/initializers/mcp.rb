MCP.configure do |config|
  # A tool whose result drifts from its outputSchema fails CI; production only reports it.
  config.validate_tool_call_results = !Rails.env.production?
  config.exception_reporter = ->(exception, server_context) { Rails.error.report(exception, context: { mcp: server_context }) }
end
