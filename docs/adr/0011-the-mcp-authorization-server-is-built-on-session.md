# The MCP authorization server is built on Session

Selvan is the OAuth authorization server for its own MCP endpoint, and it is
hand-rolled rather than Doorkeeper. Each **Assistant connecté** is one `sessions`
row (`kind: assistant`, next to `browser` and `service_account`). Its access token
(1 h) and refresh token are `generates_token_for` purposes bound to `created_at`
and a `refresh_generation` counter, so nothing about them is stored, each refresh
rotates both, and revoking is destroying the row. Login stays the hand-rolled
`Authentication`, and the native and service-account bearers already work this way.
The official `mcp` gem only does the resource-server side.

## Considered and rejected

- **Doorkeeper 6.0.** It covers the 2026-07-28 spec (CIMD, PKCE, RFC 8707/9207),
  but it is a release candidate with its own client and token tables beside
  `Session`. Keeping "password reset and account deletion revoke everything" would
  need a token-to-session link or a second revocation path.
- **rodauth-oauth.** Complete, but it is a second auth stack.

## Consequences

- Fetching CIMD documents (SSRF guards), the `/authorize` and `/token` endpoints
  and their security review are Selvan's own code.
- Signed tokens can't tell a replayed refresh token from a forged one, so there is
  rotation but no reuse detection: an old refresh token is just `invalid_grant`.
