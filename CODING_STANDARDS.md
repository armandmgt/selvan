# Coding standards

Read at review. Mechanical rules are RuboCop cops (`bin/rubocop`, house cops in
`lib/rubocop/cop/selvan/`); this file holds the judgement calls no cop can make.

## References

- **Native JSON:** [`docs/native-json-api.md`](docs/native-json-api.md): values,
  the error envelope, Jbuilder bodies, golden files.
- **Decisions:** [`docs/adr/`](docs/adr/). A change that contradicts an ADR
  updates the ADR in the same change.
- **Vocabulary:** [`CONTEXT.md`](CONTEXT.md). Names in code use its terms, not
  the ones it lists under _Avoid_.

## Controllers

- **One body per action.** Save once, then pick the response with
  `respond_to`. A private method per format (`update_json`) or an early
  `return … if request.format.json?` gives each format its own rules
  ([ADR 0009](docs/adr/0009-one-partial-update-per-resource.md)).
- **Update params list what the owner can change after creation.** Values set
  once at creation (an uploaded file, a client-generated id) stay out of them,
  in a strong-params method of their own.

## JSON bodies

- **The view lists the fields.** A shape built from the request's keys
  (iterating params, `public_send` on client input) lets the client decide the
  contract.
- **A write's side effects are in its response:** a field the save cleared or
  changed beyond what was sent (a dropped gear, a cleared flag).

## Tests

- **Golden files take their ids from fixtures.** Ids patched after the fact
  describe records that don't exist, and the native decoder tests read the
  same files.
