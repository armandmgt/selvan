# MCP conventions

How `/mcp` answers an **Assistant connecté**. Why it is a stateless controller is
[ADR 0012](adr/0012-mcp-is-served-stateless-from-a-controller.md); why its tools render their own
JSON rather than the native views is [ADR 0010](adr/0010-mcp-tools-render-their-own-representations.md);
how the assistant gets its token is [ADR 0011](adr/0011-the-mcp-authorization-server-is-built-on-session.md).
This page is the house style every tool follows. The native equivalent is
[native-json-api.md](native-json-api.md).

## The endpoint

- `POST /mcp` only, served by `McpController` with the official `mcp` gem. Each POST builds an
  `MCP::Server` (`Mcp::Server.build`) and a stateless transport, and the transport's status, headers
  and body go out as they are. `GET` gets the SDK's 405; there is no `Mcp-Session-Id`, no stream and
  no `subscriptions/listen`. Both the sessionless 2026-07-28 era and the older `initialize` handshake
  are served.
- **Auth:** the bearer is an assistant access token. `Mcp::TokenVerifier` resolves it to a
  `kind: assistant` session; the transport uses it to answer 401 challenges, and the controller sets
  `Current.session` from the same lookup and stamps `last_used_at` at most once an hour. Native and
  service-account bearers are refused.
- The 401 challenge points at the RFC 9728 metadata, `/.well-known/oauth-protected-resource/mcp`,
  which names the scopes (`read`, `planned_routes:write`) and the authorization server
  (`config.x.origin`).
- **Scopes:** each tool declares `required_scope` (`read` unless it says otherwise). A session is only
  shown the tools its scopes allow; calling one beyond them is a 403 `insufficient_scope`.
- **Rate limit:** 120 calls a minute per session. Past it: HTTP 429, `Retry-After`, and a JSON-RPC
  error with an English message.
- **Per-rider limits:** a tool that costs an upstream request also caps its calls per rider, shared by
  all their assistants, with an `Mcp::RiderLimit` (`search_places`: 60 every 10 minutes; BRouter routings
  by `create_planned_route` and re-routing `update_planned_route` calls: 40 every 10 minutes). Past it the
  tool returns `rate_limited` with when to retry, without calling upstream. The web isn't counted.

## Authorization

Selvan is its own authorization server (`Oauth::` controllers, metadata at
`/.well-known/oauth-authorization-server`), following MCP 2026-07-28:

- **Clients are CIMD only**, never registered: the `client_id` is an https URL serving
  `client_name` and `redirect_uris`. `Oauth::ClientMetadata` fetches it with SSRF guards (public
  addresses only after DNS, connection pinned to the checked address, no redirects, 3 s, 5 KB) and
  caches it for an hour. Redirect URIs match exactly, except loopback ones on any port.
- **`GET /authorize`** needs `response_type=code`, an S256 `code_challenge`, `resource` equal to
  this instance's `/mcp` and known scopes. An unusable client or redirect URI renders a page;
  anything else redirects back with the error, `state` and `iss`.
- **Consent** is asked every time. Autoriser creates a new `kind: assistant` `Session` with the
  granted scopes (`read`, plus `planned_routes:write` if requested and left ticked) and redirects
  with a signed code (`Oauth::AuthorizationCode`, 1 minute, single use through
  `refresh_generation`).
- **`POST /token`** redeems the code (PKCE, `redirect_uri`, `client_id`, `resource`) or rotates a
  refresh token; errors are RFC 6749 JSON. **`POST /revoke`** destroys the session.
- `/authorize`, `/token` and `/revoke` allow 10 requests every 3 minutes per IP.
- Password reset and account deletion revoke every assistant; web sign-out doesn't.

## Values

- **SI units, named by the key's suffix:** `distance_m`, `moving_time_s`, `avg_speed_mps`, `power_w`,
  `heart_rate_bpm`. Counts, ranks, percents and scores stay bare. No display conversions.
- **Timestamps** are ISO 8601 with the Europe/Paris offset (`Mcp::Tool.timestamp`), not UTC.
- **Names the rider typed** (activities, routes, gear, tags) come back verbatim, usually French.
  Everything else (descriptions, messages, enums) is English or a Rails key.
- **No account data:** no email, no session or token details.
- These conventions are also the server `instructions` (`Mcp::Server::INSTRUCTIONS`), which a test
  pins. Keep them short: the model reads them on every connection.

## Tools

A tool is a class under `app/lib/mcp/tools/` that inherits `Mcp::Tool` and is listed in
`Mcp::Server.tools`. It reads through `Current.user`, as the web does.

- **Success:** `result(object)` sends the object as `structuredContent` plus one JSON text block for
  clients that only read `content`.
- **Errors:** `error(code, message)` gives `isError: true` with `{ code, message }`. The codes are the
  native ones (`not_found`, `validation_failed`, …); the message is English and written for the model.
  Another rider's record is `not_found`, never a different code.
- **Output schema:** every tool declares a strict `outputSchema`: `additionalProperties: false`, every
  key `required`, and an optional value typed with `nullable(type: …)` (`[..., "null"]`). Outside
  production the SDK validates each result against it, so drift fails the tests. The exception is
  data a caller opts into, such as `get_activity`'s `path`: the key is absent unless asked for.
- **Paths** go through `PathSimplifier` (shape-preserving, to a point budget), as `[lng, lat, alt_m]`
  with coordinates rounded to 5 decimals and altitude to whole metres.
- **Lists** page like the web. A paged list is keyset-paged: `{ <items>: [...], next_cursor }`, where
  the cursor is opaque and null on the last page; a cursor the tool didn't hand out is
  `validation_failed`. A list the web shows whole (gear, planned routes) is `{ <items>: [...] }`.

## Tests

Tests drive `/mcp` through `mcp_call(tool, arguments, session:)` (the 2026-07-28 era) or
`mcp_post(body, …)` for anything else. The fixtures `sessions(:assistant_read)` and
`sessions(:assistant_write)` are users(:one)'s assistants. Every tool gets:

- the happy path;
- one test per error code it can return;
- another rider's record: `not_found` for a lookup, absent from a list, and none of their values in
  the response.
