# 23. OAuth token broker on Cloudflare Workers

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
- **Strava's API Agreement and Policy.**
  - "You may only use a single API Token for a single Developer Application". Policy 5.16(c) forbids re-using "API Tokens or authentication credentials across multiple … applications". So every app needs its own Strava registration, with its own client ID and secret.
  - Policy 5.16(a) forbids "any abstraction layer … pass-through proxy, intermediary, or aggregator that re-exposes the Strava API Materials … to third parties".
  - The developer keeps the client credentials confidential and reports a leak within 24 hours.
- **iOS.** `ASWebAuthenticationSession` (through SwiftUI's `webAuthenticationSession`, ADR-0002) accepts an `https` callback (`.https(host:path:)`), which needs the Associated Domains capability with a `webcredentials:` entry for that host. The host serves `/.well-known/apple-app-site-association` naming the app. A custom URL scheme also works, but any app can claim the same scheme.
- **Cloudflare Workers (checked 2026-11-29).** Secrets are encrypted bindings set with `wrangler secret put` and never shown again. The free plan allows 100,000 requests a day and 10 ms of CPU per request; waiting on `fetch` doesn't count as CPU. A rate limiting binding limits requests per key inside a Worker.
- **More apps are coming.** The author plans other apps that need the same kind of broker, possibly for other identity providers, and prefers Cloudflare as the cloud provider.

## Decision

We will use a token broker that runs as one Cloudflare Worker, shared by the author's apps, whose source lives in its own private repository, [`cebartling/oauth-token-broker`](https://github.com/cebartling/oauth-token-broker). It holds each app's client secret and talks only to the identity provider's OAuth endpoints. The app calls the Strava API itself.

This ADR fixes what this app relies on: the broker's contract, the rules it must keep, and the app's side. How the broker is built, tested, configured and deployed is decided in that repository's own ADRs.

### One deployment, scoped by app

- **One Worker serves every app,** with routes under `/v1/<app>/`. This app's key is `bike-components`. Each app has its own configuration in the broker: its identity provider (Strava for this app), its own provider registration (client ID and secret), scopes and Apple app ID. No credential is shared between apps (Agreement, Policy 5.16(c)).
- **The contract is provider-neutral.** Routes and bodies don't name Strava. Strava is the only provider the broker implements until another app needs another one.
- **The contract is versioned.** Installed app versions keep calling the routes they shipped with, so `v1` changes only in backward-compatible ways. A breaking change is a `v2` served alongside `v1`.

### The contract

| Route | What it does |
| --- | --- |
| `GET /v1/<app>/authorize?state=…` | Redirects (`302`) to the provider's authorize URL with the app's client ID and scopes, `redirect_uri=https://<broker host>/v1/<app>/callback` and the given `state`. For Strava: the mobile authorize URL, `response_type=code`, `approval_prompt=auto`. Without `state` it answers `400`. |
| `GET /v1/<app>/callback` | A plain page saying to return to the app. The web authentication session intercepts this URL, so a browser reaches it only outside the app. It never reads or logs its query. |
| `POST /v1/<app>/token` | JSON body `code`. Exchanges it and answers JSON `access_token`, `refresh_token`, `expires_at` (seconds since the epoch), and `scope` when the provider returns it (Strava reports granted scopes in the redirect's `scope` query, which the app reads from the callback URL). Provider extras, such as Strava's `athlete` summary, are dropped. |
| `POST /v1/<app>/refresh` | JSON body `refresh_token`. Answers `access_token`, `refresh_token` and `expires_at`. |
| `POST /v1/<app>/revoke` | JSON body `token`. Revokes the authorization and answers `204`. |
| `GET`, `POST /v1/<app>/webhook` | The provider's webhook. For Strava: answers subscription validation when `hub.verify_token` matches the app's verify token (else `403`), then answers each event `200` at once and stores nothing. |
| `GET /.well-known/apple-app-site-association` | `webcredentials` for every app's Apple app ID, this app's being `RDD45JXSRK.com.pintailconsultingllc.BikeComponents`. |

- **Statuses.** The provider's `4xx` from its token or revoke endpoint is passed through with the same status, so ADR-0011's mapping (the token endpoint answering a refresh with a `4xx` other than `429` is `authorizationRejected`) holds. A provider `5xx`, an unreadable answer, no answer within 10 seconds or a failed `fetch` answers `502`. An unknown app or route answers `404`, a wrong method `405`, a body the broker can't read `400`, a body over 8 KB `413`, an app missing its configuration `500`. The broker's own rate limit answers `429` with `Retry-After: 60`, which the app treats like Strava's `429`. Errors are JSON `{"error": "<code>"}`; the broker's [ADR-0002](https://github.com/cebartling/oauth-token-broker/blob/main/docs/adr/0002-contract-and-app-registry.md) holds the full table.
- **Scopes for this app:** `read,profile:read_all,activity:read_all`, as #3 expects. Which scope `GET /athlete`'s `bikes` needs is still unverified; ADR-0025 checks it and the broker's configuration changes if needed.

### Rules the broker keeps

- **Not a proxy.** It never forwards a request to a provider's data API (for Strava, `https://www.strava.com/api/v3`), so it doesn't re-expose it (Policy 5.16(a)).
- **No storage of tokens, codes or athlete data,** and webhook events are dropped. A device learns of a deauthorization from Strava's `401` or refused refresh, and ADR-0024 says what it then deletes. Pushing deauthorizations to devices would need device tokens stored per athlete, and is deferred.
- **Tokens and codes only in bodies,** never in URLs (ADR-0011). Its logs never hold a body, query string, header, code, token, athlete ID or secret (ADR-0016's rules).
- **No app authentication yet.** Anyone can call `/token` with a code issued to this app's Strava registration, and borrow its identity and rate limits. The redirect host and the `state` check stop codes meant for this app reaching another one. Requests to the token routes are rate-limited per client IP. App Attest is the follow-up if abuse appears.
- **Tested without the network,** test-first, like this project.
- **Only the author deploys it,** sets its secrets, logs in to Cloudflare and creates webhook subscriptions. Agents never do, in either repository.

### The app's side

- **One setting:** `TOKEN_BROKER_HOST` in `Config/BikeComponents.xcconfig`, committed like `DEVELOPMENT_TEAM` (it isn't secret; another developer overrides it in `Config/Secrets.xcconfig` with their own broker). It reaches code through an `Info.plist` key, read by the composition root and checked by the Strava adapter's configuration (ADR-0013). The app key `bike-components` is a constant in the Strava adapter. The Associated Domains entry is `webcredentials:$(TOKEN_BROKER_HOST)`; the capability is a project change the user makes in Xcode (ADR-0015).
- **Sign-in:** the app makes a random `state`, opens `https://<broker host>/v1/bike-components/authorize?state=…` in the web authentication session with callback `.https(host: <broker host>, path: "/v1/bike-components/callback")`, checks the returned `state`, and posts the `code` to `/token`. Refresh and revoke go through `/refresh` and `/revoke`. The connection port and the token actor that do this are designed in ADR-0025.
- **Sign-in always runs in the web authentication session.** Handing off to the Strava app (`strava://oauth/mobile/authorize`) needs the client ID in the app and a universal link back, so it is deferred. ADR-0014's `.onOpenURL` stays unused until then.
- **Strava's registration for this app** sets its Authorization Callback Domain to the broker's host. Moving the broker to a custom domain changes that, `TOKEN_BROKER_HOST` and the Associated Domains entry together.

### Options considered

Where the secret lives:

- **A Cloudflare Worker (chosen).** The author's preferred provider, a free plan that covers the expected load, and encrypted secrets.
- **AWS Lambda behind API Gateway or a function URL.** Works as well, with more configuration (IAM, a gateway) for the same few routes.
- **Embedding the secret in the app.** Ruled out by ADR-0022.
- **Strava's PKCE, if it exists undocumented.** Rejected: an undocumented flow can change without notice (Agreement 3.1).

Where the code lives:

- **Its own repository, shared by the author's apps (chosen).** Other apps reuse it, and it has its own language, tools, CI and deployment without adding them to this repository.
- **`broker/` in this repository.** One repository to review, but the next app would copy it or depend on this one.

How it serves several apps:

- **One deployment, routes scoped by app (chosen by the author).** One host, one deployment and one AASA file for every app.
- **One deployment per app from the same code.** Each app's secrets, rate limits and host isolated, so a compromise or a bad deploy affects one app. Not chosen: more deployments to keep in step.

Broker scope:

- **Token endpoints and webhook only (chosen).** Smallest surface, and clear of Policy 5.16.
- **A full API proxy** (the app calls the broker for everything). It is the pass-through proxy Policy 5.16 forbids, and it would put athlete data through the server.

Provider scope:

- **A provider-neutral contract with Strava implemented (chosen).** The next app with another provider keeps the same app side.
- **Strava only,** named for it. Another provider would mean a second broker or a breaking change.
- **Several providers now.** Speculative until another app needs one.

Redirect:

- **An `https` callback on the broker's host (chosen).** Only this app can receive it, through the Associated Domains entry.
- **A custom URL scheme.** No capability needed, but another app could claim the scheme and receive the code.

## Consequences

- **Easier:** no secret in the app or this repository; the app holds only a host name. The next app reuses the broker by adding its configuration.
- **Harder:** a second repository with its own setup, secrets and uptime. Strava sign-in stops working when the Worker is down or misconfigured, for every app at once. A change to the broker's `v1` contract has to keep every shipped app version working.
- **Blast radius:** every app's client secrets live in one Worker. A compromise of the Worker or the Cloudflare account exposes them all, and the codes and refresh tokens crossing it. The account uses two-factor authentication. A leaked secret is rotated in each provider's settings and reported to Strava within 24 hours (Agreement).
- **This repository** admits no broker tools and runs no broker tests: `just test` and CI are unchanged. The broker repository's own ADRs decide its language, tests, tools, configuration, logging and deployment. They also decide the setup docs (registering a Strava application, its callback domain, secrets, the webhook subscription).
- **ADR-0013:** `STRAVA_CLIENT_ID` and `STRAVA_CLIENT_SECRET` are not app settings. `TOKEN_BROKER_HOST` is the app's one broker setting, and `Config/Secrets.xcconfig` stays empty for now.
- **ADR-0014:** the Strava redirect is an `https` callback that returns to the web authentication session, not a URL the app opens. No URL scheme is registered.
- **ADR-0017:** the release environment needs no Strava secret.
- **ADR-0011:** the token endpoint the client and token actor call is the broker's, with the provider's statuses passed through. Its `detail` and logs name the broker's routes as endpoint templates.
- **Follow-ups:** the broker repository's first ADRs and code, before the Strava adapter can connect; the Associated Domains capability (the user adds it in Xcode) with the first connect code; Strava app hand-off; App Attest if the broker is abused; pushing deauthorizations to devices.
