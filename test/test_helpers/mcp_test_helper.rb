# Drives /mcp as an assistant would (docs/mcp.md). `mcp_call` speaks the sessionless
# 2026-07-28 era; `mcp_post` sends any JSON-RPC body, for the handshake era and the
# endpoint's own edges.
module McpTestHelper
  MODERN_PROTOCOL_VERSION = "2026-07-28"
  HANDSHAKE_PROTOCOL_VERSION = "2025-06-18"

  # The tool's result (`structuredContent`, `content`, `isError`), after asserting the
  # call reached it rather than failing at the protocol level.
  def mcp_call(tool, arguments = {}, session:)
    mcp_post mcp_modern_body("tools/call", name: tool, arguments: arguments), session: session,
             headers: { "Mcp-Method" => "tools/call", "Mcp-Name" => tool }

    assert_response :success
    assert_nil response.parsed_body["error"], -> { "#{tool} failed: #{response.parsed_body["error"]}" }
    response.parsed_body.fetch("result")
  end

  def mcp_post(body, session: nil, headers: {}, protocol_version: MODERN_PROTOCOL_VERSION)
    post "/mcp", params: body.to_json, headers: {
      "Content-Type" => "application/json",
      "Accept" => "application/json, text/event-stream",
      "MCP-Protocol-Version" => protocol_version,
      **(session ? mcp_bearer_for(session) : {}),
      **headers
    }.compact
  end

  def mcp_modern_body(method, id: 1, **params)
    meta = {
      "io.modelcontextprotocol/protocolVersion" => MODERN_PROTOCOL_VERSION,
      "io.modelcontextprotocol/clientCapabilities" => {}
    }
    { jsonrpc: "2.0", id: id, method: method, params: { **params, _meta: meta } }
  end

  def mcp_bearer_for(session)
    { "Authorization" => "Bearer #{session.generate_token_for(:assistant_access)}" }
  end
end

ActiveSupport.on_load(:action_dispatch_integration_test) do
  include McpTestHelper
end
