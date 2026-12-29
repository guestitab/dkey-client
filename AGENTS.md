# Repository Guidelines

`dkey-client` (module `Dkey`, `require 'dkey'`) is a host-agnostic Ruby client for the Telkey dKey API, extracted
from Guestit's app and published on RubyGems. It has no Rails dependency; the host injects the account credentials,
the unit id and the auth-token store via `Dkey.configure`. README is the public guide and holds the release steps.

## Structure

- `lib/dkey/client.rb` is the module-level wire API: `Dkey.connection`, `Dkey.request`, the retry policy, the
  `X-User-Id`/`X-Auth-Token` auth headers and the `ApiError` wrap. `lib/dkey/memory_token_store.rb` is the default
  per-process auth-token store; `lib/dkey/operation.rb` is the monadic base (`#call` returns a Result, `#call!`
  raises on failure and `#call!.value!` extracts the success value).
- One operation per file in `lib/dkey/<resource>/<action>.rb`, namespaced `Dkey::<Resource>::<Action>`. The public
  API is declared in `sig/dkey.rbs`.

## Boundary

- Domain mapping and persistence stay in the host: it translates grants and locks onto its own models, which is
  host vocabulary. The gem speaks wire vocabulary plus its own normalized constants (`Dkey::AccessGrants::KIND_*`).
- Credentials stay in the host: the client id, the secret and the unit id are injected or read from the host's own
  store. The auth-token store is injected too; the gem ships only the in-memory default.
- Error reporting stays in the host: an operation returns `Failure(error)`; the host's operation wrapper decides
  what to report.

## Commands

- `bundle exec rake` runs the specs (offline, VCR-backed) and rubocop. `bundle exec rubocop -A` autocorrects: review
  every change.

## Coding style

- Operations: `Dkey::<Resource>::<Action>`, `include Dkey::Operation`, `def call(...)`, return
  `Dry::Monads::Result`, invoke with a fresh instance (`Op.new.call(...)` / `Op.new.call!(...)`).
- Validate arguments before any network call, one guard per line (e.g.
  `argument! 'Access ID is required.' if attributes[:access_id].blank?`).
- Keep all HTTP and response normalization in `Dkey`'s module functions and the operations; never leak wire
  decisions past the operation boundary.
- No `Rails`, no app constants: the gem stays framework-free (host injects config). ActiveSupport core extensions
  are fine.
- Telkey behaviour notes live in the `dkey` skill; load it before changing endpoints, auth or retries, and
  `write-provider` before adding or changing an endpoint.

## Testing

- Stack: RSpec + VCR + WebMock, offline against recorded cassettes in `spec/fixtures/cassettes`. Use the
  operation's directory name, e.g. `access_grants/create` for `PUT /lock/codecard`.
- An operation spec sets `let(:result) { described_class.new.call(**args) }` and asserts through the
  `successful call` (`value:`) and `failed call` (`failure_class:`, optional `let(:message)`) shared examples.
- [spec_helper](spec/spec_helper.rb) selects the test URL and seeds an unexpired fake token for each example.
  For login tests, supply an empty or expired store so `AccessTokens::Upsert` actually takes the login path.
- Mirror the source tree: `spec/dkey/<resource>/<action>_spec.rb`.
- Recording needs approval, even on Telkey's test service. The VCR filters match test values only. This repo is
  public: scrub credentials, auth tokens, unit IDs, lock serials and codecard links before committing a cassette.

## Commits and pull requests

- Commits: short, imperative subject with a conventional prefix: `feat:`, `fix:`, `chore:`, `dev:`, `misc:`,
  `test:`, `docs:`. Use scoped subjects when useful (e.g., `feat(access-grants): …`).
- PR titles and bodies follow the `coexist` skill (github.com/Paul-Bob/coexist). `bundle exec rake` passes before review.
- `staging` is the default branch; `production` tracks released gems.
