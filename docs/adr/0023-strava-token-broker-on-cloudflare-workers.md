# 23. Strava token broker on Cloudflare Workers

- Status: Accepted
- Date: 2026-11-29

## Context

ADR-0022 publishes the app to the public and keeps every Strava credential of the application out of the app. Strava's OAuth needs that credential at three points, so something outside the app has to hold it.

Forces at play:

- **Strava's OAuth (developers.strava.com, checked 2026-11-29).**
  - The mobile authorize URL is `https://www.strava.com/oauth/mobile/authorize`, with `client_id`, `redirect_uri`, `response_type=code`, `approval_prompt` and `scope`. The redirect URI's host must match the application's registered "Authorization Callback Domain". Strava returns `code`, `scope` and the `state` it was given, or `error=access_denied`.
  - `POST https://www.strava.com/oauth/token` exchanges the code (`grant_type=authorization_code`) and refreshes (`grant_type=refresh_token`). Both take `client_id` and `client_secret`. The exchange's answer includes an `athlete` summary and the granted `scope`, which can be narrower than requested.
  - `POST https://www.strava.com/oauth/revoke` deauthorizes, with HTTP Basic auth of `client_id:client_secret` and the token in the form body. It answers `200` whether or not the token was found. It is the only deauthorization endpoint from June 1, 2027. Revoking invalidates every token the application holds for that athlete.
  - Strava documents no PKCE, so the app can't complete OAuth without the secret.
  - Strava's getting-started guide: "Per our API terms, you need to implement webhooks to know when an athlete has deauthorized your API application." A webhook subscription needs a callback that answers Strava's validation `GET` (echoing `hub.challenge`) and each event with a `200` within two seconds. Each application gets one subscription.
- **Strava's API Policy.** 5.16 forbids "any abstraction layer … pass-through proxy, intermediary, or aggregator that re-exposes the Strava API Materials … to third parties". The Agreement makes the developer responsible for keeping the API token (client credentials) confidential, with 24 hours to report a leak.
- **iOS.** `ASWebAuthenticationSession` (through SwiftUI's `webAuthenticationSession`, ADR-0002) accepts an `https` callback (`.https(host:path:)`), which needs the Associated Domains capability with a `webcredentials:` entry for that host. The host serves `/.well-known/apple-app-site-association` naming the app. A custom URL scheme also works, but any app can claim the same scheme.
- **Cloudflare Workers (checked 2026-11-29).** Secrets are encrypted bindings set with `wrangler secret put` and never shown again; local development reads `.dev.vars`. The free plan allows 100,000 requests a day and 10 ms of CPU per request; waiting on `fetch` doesn't count as CPU. A rate limiting binding limits requests per key inside a Worker. The runtime offers the standard web APIs (`fetch`, `Request`, `Response`, `URL`, Web Crypto), which Node.js also has.
- **ADR-0006** admits tools (programs that ship no code in the app) by the ADR that introduces them, installed as standalone binaries, pinned in CI where their version can change whether CI passes. Its package rules cover SwiftPM.
- **The author prefers Cloudflare** as the cloud provider.

## Decision

We will run a small token broker as one Cloudflare Worker, `bike-components-broker`, whose source lives in `broker/` in this repository. It holds the Strava client secret and talks only to Strava's OAuth endpoints. The app calls the Strava API itself.

### Endpoints

| Route | What it does |
| --- | --- |
| `GET /authorize?state=…` | Redirects (`302`) to Strava's mobile authorize URL with the client ID, `redirect_uri=https://<broker host>/callback`, `response_type=code`, `approval_prompt=auto`, the scopes below and the given `state`. Without `state` it answers `400`. |
| `GET /callback` | A plain page saying to return to the app. The web authentication session intercepts this URL, so a browser reaches it only outside the app. It never reads or logs its query. |
| `POST /token` | Body `code`. Exchanges it with Strava and answers `access_token`, `refresh_token`, `expires_at` and `scope`. The `athlete` summary is dropped. |
| `POST /refresh` | Body `refresh_token`. Refreshes with Strava and answers `access_token`, `refresh_token` and `expires_at`. |
| `POST /revoke` | Body `token`. Calls Strava's revoke endpoint and answers `204`. |
| `GET /webhook` | Answers Strava's subscription validation when `hub.verify_token` matches the secret, else `403`. |
| `POST /webhook` | Answers `200` at once and stores nothing (below). |
| `GET /.well-known/apple-app-site-association` | `{"webcredentials":{"apps":["<APPLE_APP_ID>"]}}`. |

- **Bodies** are `application/x-www-form-urlencoded` both ways to Strava, and JSON from the broker to the app. Tokens and codes travel only in bodies, never in URLs (ADR-0011).
- **Strava's answer is passed through.** A `4xx` from Strava's token or revoke endpoint reaches the app with the same status, so ADR-0011's mapping (the token endpoint answering a refresh with a `4xx` other than `429` is `authorizationRejected`) still holds. A Strava `5xx` or a failed `fetch` answers `502`. A request the broker can't read (missing field, wrong method, unknown route) answers `400`, `405` or `404`.
- **Scopes:** `read,profile:read_all,activity:read_all`, as #3 expects. Which scope `GET /athlete`'s `bikes` needs is still unverified; ADR-0025 checks it and changes the list here if needed.

### What it is not

- **Not a proxy.** It never forwards a request to `https://www.strava.com/api/v3`, so it doesn't re-expose the API (Policy 5.16). The app sends API requests to Strava directly with its access token.
- **No storage.** No KV, D1 or Durable Object. Tokens pass through in TLS bodies and are never kept. Webhook events are acknowledged and dropped: a device learns of a deauthorization from Strava's `401` or refused refresh, and ADR-0024 says what it then deletes. Pushing deauthorizations to devices would need device tokens stored per athlete, and is deferred.
- **No app authentication yet.** Anyone can call `/token` with a code Strava issued to this application, so a third party could borrow the application's identity and rate limits. The redirect host and the `state` check stop codes meant for this app reaching another one. App Attest is the follow-up if abuse appears. A rate limiting binding caps `/token`, `/refresh` and `/revoke` per client IP (the exact limit is set with the code).

### Configuration and secrets

- **Secrets,** set by the author with `wrangler secret put`: `STRAVA_CLIENT_SECRET` and `STRAVA_WEBHOOK_VERIFY_TOKEN`. For local runs, `broker/.dev.vars` (git-ignored, added to `.gitignore` before the file exists).
- **Variables** in `broker/wrangler.jsonc`, committed: `STRAVA_CLIENT_ID` (public: it appears in every authorize URL), `STRAVA_SCOPES` and `APPLE_APP_ID` (`RDD45JXSRK.com.pintailconsultingllc.BikeComponents`, the committed team ID and bundle ID). The app holds none of them: it only knows the broker's host.
- **Host:** the Worker's `workers.dev` host first. Strava's Authorization Callback Domain is set to it. Moving to a custom domain changes the callback domain, the app's broker host setting and its Associated Domains entry in one change.
- **The app's setting:** `STRAVA_BROKER_HOST` in `Config/BikeComponents.xcconfig`, committed like `DEVELOPMENT_TEAM` (it isn't secret; another developer overrides it in `Config/Secrets.xcconfig` with their own broker). It reaches code through an `Info.plist` key, read by the composition root and checked by the Strava adapter's configuration (ADR-0013). The Associated Domains entry is `webcredentials:$(STRAVA_BROKER_HOST)`; the capability is a project change the user makes in Xcode (ADR-0015).

### The app's side

- The app makes a random `state`, opens `https://<broker host>/authorize?state=…` in the web authentication session with callback `.https(host: <broker host>, path: "/callback")`, checks the returned `state`, and posts the `code` to `/token`. Refresh and revoke go through `/refresh` and `/revoke`. The connection port and the token actor that do this are designed in ADR-0025.
- **Sign-in always runs in the web authentication session.** Handing off to the Strava app (`strava://oauth/mobile/authorize`) needs the client ID in the app and a universal link back, so it is deferred. ADR-0014's `.onOpenURL` stays unused until then.

### Code, tools and tests

- **JavaScript (ES modules), standard web APIs only, no npm packages.** There is no `package.json`. The Worker is a `fetch` handler whose Strava calls go through an injected `fetch`, so tests answer them in memory.
- **Tests run with Node.js's built-in test runner** (`node --test`), test-first like the rest of the project, with no live network. `just broker-test` runs them, and `just test` runs them after the Swift tests, so CI's `just test` covers the broker.
- **Tools admitted (ADR-0006):** Node.js (MIT, `brew install node`) to run the tests, and Wrangler (MIT OR Apache-2.0, `brew install wrangler`) to run locally and deploy. Both are standalone Homebrew binaries, unpinned locally. In CI, the setup action installs Node.js with `actions/setup-node` (GitHub's `actions` org, by major tag) at an exact version, `26.13.1`, and prints it. Wrangler doesn't run in CI.
- **Deploying is the author's job:** `just broker-deploy` runs `wrangler deploy` from `broker/`. Agents never deploy the Worker, run `wrangler secret put`, log in to Cloudflare or create the webhook subscription. `docs/broker.md` describes the one-time setup: registering the Strava application, setting its callback domain, the secrets, the first deploy and the webhook subscription.
- **Logging:** one line per request with method, route, status and duration, through `console.log` into Workers Logs. Never a body, query string, header, code, token, athlete ID or the secret (ADR-0016's rules, applied to the Worker).

### Options considered

Where the secret lives:

- **A Cloudflare Worker (chosen).** The author's preferred provider, a free plan that covers the expected load, encrypted secrets, and standard web APIs that Node.js can test.
- **AWS Lambda behind API Gateway or a function URL.** Works as well, with more configuration (IAM, a gateway) for the same few routes.
- **Embedding the secret in the app.** Ruled out by ADR-0022.
- **Strava's PKCE, if it exists undocumented.** Rejected: an undocumented flow can change without notice (Agreement 3.1).

Broker scope:

- **Token endpoints and webhook only (chosen).** Smallest surface, and clear of Policy 5.16.
- **A full API proxy** (the app calls the broker for everything). It would let the broker add the token and cache responses, but it is the pass-through proxy Policy 5.16 forbids, and it would put athlete data through the server.

Language and tooling:

- **JavaScript with Node's test runner, no packages (chosen).** Two Homebrew tools, nothing in the package graph to vet.
- **TypeScript with `tsc`.** Type checking for a few hundred lines would cost another CI-pinned tool. Revisit if the broker grows.
- **Vitest with Cloudflare's Workers pool.** Runs tests in the Workers runtime, but brings npm packages, which would need their own dependency checks.

Redirect:

- **An `https` callback on the broker's host (chosen).** Only this app can receive it, through the Associated Domains entry.
- **A custom URL scheme.** No capability needed, but another app could claim the scheme and receive the code.

## Consequences

- **Easier:** no secret in the app or the repository; the app holds only a host name. The broker is small enough to read in one sitting and tested without the network.
- **Harder:** a second deployable with its own setup, secrets and uptime. Strava sign-in stops working when the Worker is down or misconfigured. Each change to the broker is deployed by the author.
- **ADR-0013:** `STRAVA_CLIENT_ID` and `STRAVA_CLIENT_SECRET` are not app settings. `STRAVA_BROKER_HOST` is the app's one Strava-related setting, and `Config/Secrets.xcconfig` stays empty for now. `README.md` says so.
- **ADR-0014:** the Strava redirect is an `https` callback that returns to the web authentication session, not a URL the app opens. No URL scheme is registered.
- **ADR-0017:** the release environment needs no Strava secret. The setup action installs Node.js and prints its version.
- **ADR-0011:** the token endpoint the client and token actor call is the broker's, with Strava's statuses passed through. Its `detail` and logs name the broker's routes as endpoint templates.
- **Risks:** codes and refresh tokens cross the broker, so a compromise of the Worker or the Cloudflare account exposes them in transit, and the client secret with them. The account uses two-factor authentication, and a leaked secret is rotated in Strava's settings and reported to Strava within 24 hours (Agreement).
- **Follow-ups:** the user adds the Associated Domains capability in Xcode with the first connect code; Strava app hand-off; App Attest if the broker is abused; pushing deauthorizations to devices.
