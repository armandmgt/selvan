# MCP is served stateless from a controller

The MCP endpoint uses the official `mcp` gem in stateless mode, from a plain
`McpController < ActionController::API` on `/mcp` that builds an `MCP::Server` per
request and passes the transport's status, headers and body through untouched.
Every exchange is one POST answered with one response: no `Mcp-Session-Id`, no
GET stream, no `subscriptions/listen`, so no progress or log notifications and no
sampling, elicitation or roots.

## Why

Production is kamal-proxy → Thruster → one Puma process with 3 threads. Thruster
cuts any response at 30 s and kamal-proxy times out waiting for headers at 30 s,
and an open stream holds one of the 3 threads that also serve the web app. Selvan's
tools are short reads and planned-route writes that need none of what streaming
buys. The 2026-07-28 spec is sessionless anyway and lets a server answer with
plain JSON.

## Considered and rejected

- **Mounting the SDK's transport** (`mount transport => "/mcp"`). It is the only
  way to hold streams open, and no Selvan controller runs inside it, so `Current`
  would be set from inside the SDK instead of by a `before_action`.
- **fast-mcp.** Only speaks the 2024-11-05 HTTP+SSE transport the spec deprecated,
  and is unmaintained. It came in only through the dev-only `rails-mcp-server`,
  which is dropped from the Gemfile.
- **Hand-rolling the protocol.** Both the 2026-07-28 sessionless era and the older
  `initialize` handshake have to be served, against a spec that changes several
  times a year; the SDK passes the conformance suite.

## Consequences

- Selvan code lives under `Mcp::` (default Zeitwerk spelling, no acronym inflection)
  so it never reopens the gem's `MCP`.
- Tools a session's scopes don't allow are left out when the server is built.
- Streaming later is a fresh effort needing all of: the mount pattern, a higher
  Thruster `HTTP_WRITE_TIMEOUT`, more Puma threads or a separate process for
  `/mcp`, and a subscription bus if Puma ever runs workers.
