# Runflare user API migration

The Flutter presentation layer is intentionally unchanged. User authentication and application data are sent through `RunflareClient` in `lib/core/runflare_client.dart`. The compatibility query/auth facade preserves the data access contract used by the existing screens, but it performs HTTP requests to the Runflare API and does not use the Supabase SDK or Supabase endpoints.

## Backend service

The API implementation is the FastAPI trading service in `heydarlouam/biquote_Trading`. Deploy that repository as a separate Runflare service. The Trust Money Flutter app does not contain a second trading engine.

The service needs a persistent writable data directory. Configure its SQLite database and backup directory on persistent storage, not an ephemeral container layer:

- `TRADING_DATABASE_PATH=/data/trading.sqlite3`
- `TRADING_BACKUP_DIR=/data/backups`

Required backend secrets:
- `TRADING_ADMIN_KEY`: at least 24 characters.
- `ACCOUNT_KEY_PEPPER`: at least 32 characters.

Required market configuration:
- `BIQUOTE_SYMBOLS`: comma-separated tradable symbols, for example `BTCUSD,ETHUSD,UKOIL,US30,USOIL,XAGUSD,XAUUSD`.
- `TRADING_DEFAULT_BALANCE=0` for new demo accounts.

For Flutter Web, set `TRADING_CORS_ORIGINS` to the exact HTTPS origin of the deployed app (scheme and host only, no path or wildcard). Mobile clients do not use browser CORS.

Keep the SQLite data directory persistent and enable the service's scheduled backup settings. Losing this file loses the service's users, sessions, demo accounts, tickets, messages, wallets and transaction records.

## Flutter API URL

The app reads the API base URL at build time. Do not put backend secrets in the Flutter app.

```bash
flutter pub get
flutter build web --release \
  --dart-define=RUNFLARE_API_URL=https://YOUR-RUNFLARE-SERVICE-DOMAIN
```

For local development:

```bash
flutter run \
  --dart-define=RUNFLARE_API_URL=http://127.0.0.1:8000
```

Replace the placeholder with the actual HTTPS URL assigned by Runflare. The app cannot connect to the hosted service until that URL is configured.

## User API contract

| User feature | Runflare backend routes |
| --- | --- |
| Sign up / sign in / refresh / sign out | `POST /auth/register`, `POST /auth/login`, `POST /auth/refresh`, `POST /auth/logout` |
| Session identity and login rate limit | `GET /auth/me`, `POST /auth/rate-limit` |
| Profile and account summary | `GET /profile`, `PATCH /profile`, `GET /account` |
| Instruments, orders, positions and trade history | `GET /instruments`, order GET/POST/PATCH/DELETE, `GET /positions`, `POST /positions/{id}/close`, `GET /history` |
| Wallets and funding | `GET /wallets`, `GET /transactions`, `POST /transactions/deposit`, `POST /transactions/withdrawal`, `PATCH /transactions/{id}/tx-hash` |
| Support tickets and messages | ticket GET/POST, `GET/POST /tickets/{id}/messages`, `POST /tickets/{id}/messages/read` |

All routes are authenticated with the Runflare bearer session except registration, login, refresh, and the rate-limit check.

## Live updates

Biquote market prices and candles remain connected to the existing Biquote HTTP/SignalR feed; that connection is not a Supabase dependency.

The compatibility realtime channel currently checks authenticated API snapshots every two seconds and dispatches insert/update/delete deltas to existing user screens. This preserves current screen behavior and manual refresh flows, but it is polling-based rather than a server-pushed Supabase Realtime connection.

## Existing Supabase data

This change replaces the app's live data/auth transport; it does not automatically copy existing Supabase Auth users, profiles, balances, tickets, transactions or wallet rows into the new SQLite database. Existing production data must be exported and migrated separately before switching existing customers to the new authentication service. No Supabase credentials or database export were present in this repository review, so no production records have been imported.
