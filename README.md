# dkey-client

A Ruby client for the [Telkey (dKey) API](https://manager.telkey.com/api/v2/). Each endpoint is one operation class
that returns a [dry-monads](https://dry-rb.org/gems/dry-monads/) `Result`. The gem handles authentication, retries
and response normalization. Your app supplies the account credentials and unit ID and keeps the issued codecards.
The gem includes an in-memory login token store and does not require Rails.

[Guestit](https://guestit.se) built it and runs it in production.

Requires Ruby 4.0 or later.

## Installation

```ruby
# Gemfile
gem 'dkey-client'
```

Run `bundle install`. If your app does not use `Bundler.require`, load the client with `require 'dkey'`.

## Configuration

Configure the client once before the first request. The default URL is **production**. This example selects
Telkey's test service explicitly; it still makes real requests. Use credentials for the selected environment.

```ruby
Dkey.configure do |config|
  config.client_id   = ENV.fetch('TELKEY_CLIENT_ID') # the api_key; doubles as the X-User-Id header
  config.secret      = ENV.fetch('TELKEY_SECRET')    # the api_secret
  config.unit_id     = ENV.fetch('TELKEY_UNIT_ID')
  config.base_url    = 'https://test.telkey.com/api/v2/'
end
```

| Setting | Default | What it does |
| --- | --- | --- |
| `client_id` | `nil` | The account's api key, sent as the `X-User-Id` header and used to log in. |
| `secret` | `nil` | The account's api secret, used to log in. |
| `unit_id` | `nil` | The unit every lock listing scopes to. |
| `base_url` | `https://manager.telkey.com/api/v2/` | API root. |
| `timeout` | `nil` | Faraday request timeout in seconds. |
| `token_store` | `Dkey::MemoryTokenStore.new` | Where the minted auth token persists. |

## Auth tokens

Telkey mints an auth token on `POST login` and the response carries no expiry, so the gem holds a token for 12
hours and then logs in again. Every authenticated call sends `X-User-Id` (the client id) and `X-Auth-Token` (the
minted token); `AccessTokens::Upsert` reads the store first and only logs in when the stored token is missing or
expired.

The default [Dkey::MemoryTokenStore](lib/dkey/memory_token_store.rb) keeps one token per process. To share
a login across processes, set `config.token_store` to a store scoped to the account and environment.
`read` must return `nil` for an expired or missing token: `AccessTokens::Upsert` trusts any token it gets.
`save(access_token:, expires_at:)` must persist **and return** the token object. Both methods return tokens
that respond to `access_token`.

## Usage

Operations live under `Dkey::<Resource>::<Action>`. Build a fresh instance for every call:

```ruby
result = Dkey::Locks::Index.new.call

if result.success?
  result.value!   # => [{ external_id: 'A1B2C3', name: 'Front door', status: 'online', charge: nil, keys: [...] }]
else
  result.failure  # => a Dkey::Error or a Faraday::Error
end
```

`call` returns `Success(value)` or `Failure(error)`. `call!` raises the underlying error on failure but still
returns a `Success` on success. Use `call!.value!` to get the value directly.

The gem covers codecards (`AccessGrants::Create`, `AccessGrants::Delete`), the unit's locks (`Locks::Index`) and
the login (`AccessTokens::Upsert`, which the client calls for you).

### Grants and locks

A grant is a codecard: a time-bound guest link for one lock. Telkey has no reusable keys and no permanent grants,
so only the time-controlled kind (`kind: 'tca'`) is supported, always with a validity window; anything else is
refused before any request. This example **issues a codecard**. Set `TELKEY_LOCK_SERIAL` to the chosen
lock's `external_id` from `Locks::Index`:

```ruby
start_date = Time.now.utc + 1.hour
grant = Dkey::AccessGrants::Create.new.call!(
  attributes: {
    access_id: ENV.fetch('TELKEY_LOCK_SERIAL'),
    kind: 'tca',
    label: 'Guest',
    start_date: start_date,
    end_date: start_date + 2.days
  }
).value!
```

Save `grant.fetch(:external_id)` and `grant.dig(:metadata, :raw, :link)` securely. The provider returns a
share link (`https://…/a/<token>`); the gem extracts its token as the **codecard ID**, not the lock serial.
Telkey has no grant list or webhook to recover it later. To deactivate that card:

```ruby
Dkey::AccessGrants::Delete.new.call(
  attributes: { external_id: grant.fetch(:external_id), kind: 'tca' }
)
```

Deactivation is idempotent: an already-deactivated card still returns 200, while an unknown ID answers 403.

`Locks::Index` returns every lock of the configured unit in one call — Telkey has no filters and no paging. The
wire reports no connectivity or battery level, so a listed lock reads as `online` with a blank charge, and an
empty lock label falls back to the serial number.

### Errors

| Class | Raised when |
| --- | --- |
| `Dkey::ArgumentError` | The arguments are unusable. Raised before any request, with a message the host can show as it is. |
| `Dkey::ApiError` | Telkey answered with an error status. `#status` holds the HTTP status. |
| `Dkey::Error` | The parent of the two above, also raised when the client id, secret or unit id is missing. |

### Retries and delivery

Reads retry 429/502/503/504, timeouts and connection-level failures with backoff. A codecard create and the login
never retry, since `PUT /lock/codecard` has no provider idempotency key. The deactivation is idempotent and retries
a connection-level failure only. After a failed write:

```ruby
error.is_a?(Dkey::ApiError) && error.unapplied? # the write certainly did not take, so a retry is safe
```

A timeout or server error can mean the codecard was issued but the response was lost. Record the attempt as
unresolved and check with the provider rather than automatically issuing a second card.

## Type signatures

The gem ships RBS for its public API in [sig/dkey.rbs](sig/dkey.rbs). `rbs collection install` picks it up from your
`Gemfile.lock`, so Steep sees it with no extra setup.

## Development

```sh
bundle install
bundle exec rake        # specs and RuboCop
bundle exec rspec       # specs only
bundle exec rubocop -A  # autocorrect; review every change
```

From the gem checkout, `bundle exec rspec spec/dkey/access_grants/create_spec.rb` exercises codecard creation
using VCR and WebMock without real credentials. Recording a new cassette needs authorization and live
credentials. The [VCR filters](spec/spec_helper.rb) match the configured test values only. Scrub the client
ID, secret, unit ID, auth token, lock serials and codecard links before committing — this repo is public.

## Releasing

1. Bump `Dkey::VERSION` in `lib/dkey/version.rb` and move the `Unreleased` notes in `CHANGELOG.md` under the new
   version.
2. Commit on `staging` and run `bundle exec rake`.
3. Run `gem signin` once per machine. The gem requires MFA, so every push asks for a one-time code.
4. Run `bundle exec rake release`. It builds `pkg/dkey-client-<version>.gem`, tags `v<version>`, pushes the branch
   and the tag, and pushes the gem to RubyGems.
5. Fast-forward `production` to the release tag.

## License

MIT. See [LICENSE](LICENSE).
