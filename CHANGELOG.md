# Changelog

## Unreleased

- New `websocketRegisterNews` and `websocketRegisterMarket` on
  `NewsDataApiClient` and `NewsDataApiWebSocket`. `websocketRegisterNews`
  takes the parameters of `websocketRegister` and posts to
  `/2/websocket/register/news`; `websocketRegisterMarket` registers a
  financial-market news query at `/2/websocket/register/market`: it takes the
  same filters without `category`, `excludeCategory` and `region`, plus
  `marketId`, and needs market access on the plan (a 403 throws
  `NewsdataAuthException`). The endpoint selects the feed, so no `news_type`
  is sent. Each method validates against its own parameter list, a `rawQuery`
  included, and a `news_type` from the caller is rejected before any request.
- New `Endpoint.websocketRegisterNews` and `Endpoint.websocketRegisterMarket`.
  `Endpoint.websocketRegister` is deprecated (`@Deprecated`), now names the
  news endpoint (its value is `websocket_register_news`), and will be removed
  in a future release.
- `websocketRegister` is deprecated (`@Deprecated`) on both classes and will
  be removed in a future release. It still registers a news query exactly as
  `websocketRegisterNews` does, at `/2/websocket/register/news`. Code analyzed
  with `--fatal-infos` fails on its call sites until they move to the new
  methods.
- A market registration's streamed articles decode through `articlesV2`, with
  `ArticleV2.marketId` and `ArticleV2.ticker` set and no `category` or
  `ai.region`. `websocketFetch` entries carry `stream_type` (`news` or
  `market`).

## 0.5.0

- `scrollAll` and `paginate` throw `NewsdataValidationException`, before any
  request, for every endpoint that does not page: the sources endpoints and
  the three WebSocket endpoints (the WebSocket ones used to send a request).
  The message now names the endpoint, an unknown one included.
- `scrollAll(maxResults:)` and `paginate(maxPages:)` reject a value below 1
  with `NewsdataValidationException` before any request. A `maxResults` of 0
  used to return the whole first page and a negative one threw a
  `RangeError`; a `maxPages` of 0 or less used to return the first page.
- A `sentiment_score` of NaN or infinity is rejected with
  `NewsdataValidationException` instead of being sent; a score given as a
  string is sent without surrounding whitespace.
- Documentation: the README and examples use API v2 first, count methods
  are described as per-interval counts, and "real-time" now refers only to
  the WebSocket stream. The examples print a short message and exit with
  status 1 when the key is missing or a request fails.

## 0.4.0

- Fixed: the API key no longer appears in error messages, their `cause` or
  log lines (a network error or a failed WebSocket handshake used to carry
  the request URL with the key). `redactApiKey` now also cleans free text.
- Fixed: a refused real-time connection no longer emits the server's error
  response as news. A 1008 close throws `NewsdataWebSocketAuthException`
  with the server's explanation as `message`, its error code as `code` and
  the response as `responseBody` (both new on `NewsdataWebSocketException`).
- Fixed: with `reconnect: false`, a close other than 1000 / 1001 (such as
  1011, 1012 or 1013) throws `NewsdataWebSocketException` instead of ending
  the stream as if it were normal.
- Fixed: the reconnect delay keeps growing while the server refuses the
  connection; it resets only after a connection it accepts.
- Fixed: cancelling a stream's subscription closes its connection and ends
  any reconnect wait at once, even while no news arrives. Each `stream()`
  call keeps its own connection, so two streams on one object no longer
  close each other; `close()` ends all of them. Responses that arrive while
  the subscription is paused are buffered.
- Fixed: a handshake that times out is closed instead of being left open, and
  a handshake failure counts as a refusal only when the platform reports HTTP
  401 or 403 (no longer when "401" appears anywhere in the URL).
- Fixed: on a 429, a `Retry-After` longer than `retryBackoffMax` throws
  `NewsdataRateLimitException` at once with `retryAfter` set; a shorter one
  is waited plus one second.
- Fixed: the request timeout covers reading the response body too.
- Fixed: response bodies are decoded as UTF-8 (older `package:http` versions,
  as resolved on Dart 3.2, decoded them as latin1).
- `websocketRegister(rawQuery: ...)` works; `news_type` is added after
  validation and is no longer accepted from the caller.
- `count`, `cryptoCount` and `marketCount` take `fromDate` / `toDate` as
  optional, so the dates can come from a `rawQuery` instead (one of the two
  is still required). `scrollAll` and `paginate` take a `rawQuery`.
- Documentation fixes; the README shows how to send keepalive pings on native
  platforms.
- Fixed: v1 `Article` now carries `fetchedAt`, `aiSummary`, `duplicate` and,
  on crypto articles, `coin`; the API sends them, but they were dropped.

## 0.3.0

- Added `ArticleV2` and `response.articlesV2` for v2's article layout, which
  renames and regroups the v1 fields: `id` for `article_id`, `url` for `link`,
  `publishedAt` for `pubDate`, `metaDescription` for `description`, `keyword`
  for `keywords`, `ticker` for `symbol`, and the `source`, `media` and `ai`
  groups for the flat `source_*`, `image_url` / `video_url` and
  `sentiment` / `ai_tag` / `ai_region` / `ai_org` fields. New in v2:
  `ai.summary`, `fetchedAt`, `duplicate`, `coin` and `marketId`. The v2
  endpoints and the real-time stream carry this layout; `Article` and
  `response.articles` continue to model v1. A field your plan does not include
  arrives as the API's notice string in place of the data — decoding tolerates
  it, and the new `isPlanNotice(value)` tells it apart from real data.
- Added the v2 endpoints: `newsV2`, `marketV2`, `cryptoV2`, `sourcesV2`,
  `countNewsV2`, `countMarketV2`, `countCryptoV2`, each with typed named
  parameters for v2's filter vocabulary (`sourceUrl` / `excludeSourceUrl`
  replace the four domain filters, `sourcePriority` replaces `priorityDomain`,
  `content` replaces `fullContent`). `Endpoint.newsV2` and friends work with
  `scrollAll` / `paginate`. There is no `/2/archive` — `newsV2` covers
  historical news through `fromDate` / `toDate`.
- `NewsdataResponse` now reads the v2 envelope's `total_results` / `next_page`
  as well as v1's `totalResults` / `nextPage`, so `totalResults` and
  `nextPage` are populated whichever version answered.
- Added the `excludeDomainUrl` filter to the v1 endpoints that accept it
  (everything but `sources`); it joins the `domain` mutually-exclusive group.
- A 429 whose body says the API credits are exhausted now throws
  `NewsdataApiLimitExceededException` (the account's whole pool) or
  `NewsdataApiKeyLimitExceededException` (this one key's cap). Both extend
  `NewsdataRateLimitException`, so existing catches keep working. The new
  `RegistrationLimitExceeded` code — every real-time registration the plan
  allows is in use — is likewise never retried, but keeps the plain
  `NewsdataRateLimitException`, since it is about slots rather than credits.
- **Breaking:** the real-time service moved to API v2. The management endpoints
  are now `/2/websocket/{register,fetch,delete}`, `news_type` is `news` rather
  than `latest`, and `websocketRegister` takes the v2 filter vocabulary:
  `sourceUrl` / `excludeSourceUrl` replace `domain`, `domainUrl`,
  `excludeDomain` and `excludeDomainUrl`, `sourcePriority` replaces
  `priorityDomain`, and `content` replaces `fullContent`. Streamed responses
  and `websocketFetch` now carry `total_results`, and `websocketFetch` answers
  with a flat `results` list (one entry per query, each with a new `last_used`
  timestamp) rather than nesting it under `results['queries']`. Streamed
  articles use the v2 layout, so `Article` and `response.articles` — which
  model v1 — no longer fit them; decode them with `response.articlesV2`.
- **Breaking:** `baseUrl` is now the API root without a version segment
  (`https://newsdata.io/api/`); the endpoint paths carry `1/` or `2/`. Drop the
  trailing `1/` if you override it.

## 0.2.1

- A 429 whose body says the API credits are exhausted is no longer retried.
  Waiting out a backoff cannot conjure more credits, so an exhausted quota is
  a permanent failure; a transient rate limit still retries as before.

## 0.2.0

- Added real-time news streaming over WebSocket: `NewsDataApiWebSocket` with
  `websocketRegister`, `websocketFetch`, `websocketDelete` and a `stream`
  that reconnects on transient drops with a capped exponential backoff.

## 0.1.0

- **Breaking:** the market `symbol` filter was renamed to `marketId`
  (`market_id` on the wire) and the old name removed. `Article` models both
  `symbol` and `marketId`.
- Documentation: OpenAPI 3.1 spec link, brand logo, and package-registry
  names in the related-libraries footer.

## 0.0.2

- First release via automated tokenless OIDC publishing from GitHub Actions
  (Trusted Publisher configured on pub.dev). No source changes.

## 0.0.1

Initial release.

- `NewsDataApiClient` with typed named-parameter methods for all 8 endpoints
  (`latest`, `archive`, `crypto`, `sources`, `market`, `count`,
  `cryptoCount`, `marketCount`).
- Client-side parameter validation (mutually-exclusive groups,
  `sentiment_score` requires `sentiment`, `size` 1–50,
  `from_date`/`to_date` required on count endpoints, `rawQuery` parsing).
- Typed exception hierarchy: `NewsdataException` →
  `NewsdataValidationException`, `NewsdataApiException` (→ `NewsdataAuthException`,
  `NewsdataRateLimitException`, `NewsdataServerException`),
  `NewsdataNetworkException`.
- Retries with exponential backoff and `Retry-After` parsing
  (integer seconds + HTTP-date).
- Two pagination helpers: `scrollAll` (merged) and `paginate`
  (`Stream<NewsdataResponse>`).
- Configurable `http.Client` injection, request timeout, and optional
  logger callback (API key is redacted in logged URLs).
- Typed `Article` deserialization with all server fields including AI
  enrichments (`aiTag`, `aiRegion`, `aiOrg`, `sentiment`, `sentimentStats`).
- 34 unit tests using `package:http/testing` mocks — no network needed.
- Compatible with Dart 3.0+ and Flutter 3.0+; works on iOS, Android, Web,
  and Desktop in pure Dart with no platform channels.
