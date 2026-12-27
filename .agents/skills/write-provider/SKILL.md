---
name: write-provider
description: "Add or change a Telkey endpoint: the wire operation in the dkey-client gem, with VCR or WebMock specs."
---

# Write provider

## Choose where the change goes

- Wire calls, request shapes, retries, auth and response normalization live in this gem as
  `Dkey::<Resource>::<Action>`. Domain mapping, persistence, imports and jobs live in the host app. A new or
  changed endpoint is a gem change; a new use of an existing endpoint is a host change.
- Load the `dkey` skill for the API behaviour facts before changing endpoints, auth or retries.

## Gem operation

Follow [AccessGrants::Create](../../../lib/dkey/access_grants/create.rb) for validation, request construction
and extracting `data[:link]` from the Telkey response envelope.

- Invoke a fresh instance. `Op.new.call(...)` returns a `Dry::Monads::Result`; `Op.new.call!(...)` raises on
  failure and returns the `Success` otherwise. Use `.value!` to extract its value.
- Validate arguments up front with `argument!`, one guard per line, before any network call. A refusal is a
  sentence the host can show as it is.
- `Dkey.request` owns the Faraday connection, retries, the `X-User-Id`/`X-Auth-Token` headers and the `ApiError`
  wrap; an operation never builds its own client. `AccessTokens::Upsert` posts the login through it
  with `headers: {}`, since the auth headers come from the token it is minting.
- Auth tokens persist through the injected token store (`read` / `save(access_token:, expires_at:)`); a new call
  that needs auth goes through `Dkey.request` and never mints a token itself.
- Normalize the response inside the operation (snake_case keys; kinds from the `Dkey::AccessGrants` constants) so
  the host reads one shape. For codecards, `metadata[:raw]` holds the `data` hash, not the whole response.
- A non-idempotent write sends once: the retry middleware never retries `post` or `put`. After a failed write,
  `ApiError#unapplied?` separates "did not land" from "delivery unknown". The host must track ambiguous
  attempts; there is no grant list to query and a repeated create risks issuing a second card.
- Declare the public API in `sig/dkey.rbs`.

## Spec

Use the [creation spec](../../../spec/dkey/access_grants/create_spec.rb) for cassette-matching dates, label
and serial, the exact return shape and a WebMock timeout that verifies the PUT was sent once.

- Stack: RSpec + VCR + WebMock, offline. Mirror the source tree: `spec/dkey/<resource>/<action>_spec.rb`,
  cassettes in `spec/fixtures/cassettes/<resource>/<action>.yml`.
- Cover blank-argument refusals, the happy path against a cassette or an exact WebMock stub (status, body and
  content type mirror the transport) and the absence of retries on POST and PUT. Status refusals and `unapplied?` are
  covered once in `spec/dkey_spec.rb`; an operation spec does not repeat them.
- Cassette recording makes live Telkey calls and needs the owner's go-ahead first. An unmatched
  VCR interaction is evidence of request drift until a comparison of method, path, query, body and response
  envelope explains it. After authorized recording, keep only the interactions the spec uses; the `spec_helper`
  filters replace the credentials with `[TELKEY_API_KEY]` / `[TELKEY_API_SECRET]` / `[TELKEY_UNIT_ID]` /
  `[TELKEY_AUTH_TOKEN]`, and scrub any real lock serials or codecard tokens from the cassette before committing —
  this repo is public.

## Verify

```bash
bundle exec rspec spec/dkey/access_grants/create_spec.rb  # substitute the changed operation's spec
bundle exec rake   # spec + rubocop
```
