# Sentorr networking

`lib/shared/net/` adapts the relevant Senpwai patterns: injectable Dio, body-aware
POST caching, scoped cancellation, host concurrency, bounded rate-limit retries,
and configurable HTTP transport. It does not import Senpwai's app identity, settings,
provider routes, cookie directory, browser runtime or download subsystem.

## Ownership

```dart
final network = NetworkClient(cacheDirectory: sentorrCacheDirectory);
final imdb = ImdbRepository(network.dio);
try {
  final page = await imdb.searchTitles(ImdbSearchFilters(term: 'matrix'));
  // Domain data, not GraphQL edges.
} finally {
  await network.close();
}
```

The embedding application supplies its own writable Sentorr cache directory.
Without it, the store is in-memory. `NetworkClient` closes the transport and any
store it creates; injected stores remain caller-owned. `clearCache()` clears
cached entries. No application singleton or Flutter UI bootstrap is required.

## Behavior

- 15-second connect timeout, 20-second send/receive timeouts, 3-minute idle
  connection timeout. These do not impose a total end-to-end request deadline.
- Four in-flight requests per host by default. Queued cancellation removes work
  without consuming a permit. Pass `perHost` to configure the application limit;
  it is not a claim about IMDb's provider quota.
- Explicit `CancelToken`s and Senpwai-style scoped cancellation propagate through
  queued work and rate-limit waits.
- Caching is off for generic requests. IMDb explicitly marks its GraphQL POSTs
  as read-only and opts them into caching. Cache keys hash the URL, body and
  representation/session headers, so different variables/locales cannot share
  an entry. Search/autocomplete use 2 minutes; catalog/detail pages use 1 hour.
- `refresh: true` forces a network fetch. Read-only GraphQL failures and partial
  responses with `errors` are not cached, even when HTTP status is 200. No stale
  error/network fallback is enabled. Cache hits are subject to the operation's
  maximum age.
- `isCachedResponse`/`isOfflineFallback` (`cache.dart`) tell a fresh hit from
  a cached answer served because the network gave none, which may be stale.
- A request extra `maxResponseBytesKey` caps the decoded body; larger
  responses fail with a `ResponseTooLarge` cause instead of buffering.
- Host permits are released ahead of the cache, since a cached answer to a
  failed request skips the later error handlers.
- One HTTP 429 retry for GET/HEAD or explicitly marked replayable read POSTs.
  Honor Retry-After seconds/date values up to 30 seconds; longer values surface
  the original error. CancelToken cancels the wait. Mutation/stream requests,
  403/202 responses and schema errors are not automatically replayed.
- `Logger('sentorr.net')` emits FINE records for method, host/path, status/error
  type and elapsed time. The embedding app configures logging listeners/level.
  Query strings, bodies, headers, credentials and response contents are omitted.
- HTTP/2 is preferred for ordinary API requests. Stream and byte responses use
  Dio's native HTTP/1.1 transport, covering update and torrent metadata transfers.
  A release APK transfer finished in 42 seconds over HTTP/1.1, while the HTTP/2
  comparison reached 90% at the four-minute deadline. In a small live IMDb
  benchmark HTTP/2 completed three sequential and four concurrent requests
  roughly 21–23% faster. The wrapper falls back to HTTP/1.1 and closes both
  transports. Transport-error replay is restricted to body-free GET/HEAD.
  `http2: false` selects HTTP/1.1 for all requests.

Dependency constraints live in `pubspec.yaml`; `pubspec.lock` records resolved
versions. Check those files when changing the transport.

## Verification

```sh
flutter analyze
flutter test test/shared/net test/imdb
```

Local HTTP-server tests verify cache body isolation, refresh/clear, persistent
cache reopening, GraphQL failure rejection, safe logs, cancelled queues, bounded
429 retry, cancellation during cooldown and HTTP/1 compatibility with HTTP/2
preference enabled. Opt-in live catalog checks are documented in the [IMDb guide](IMDB/README.md).
