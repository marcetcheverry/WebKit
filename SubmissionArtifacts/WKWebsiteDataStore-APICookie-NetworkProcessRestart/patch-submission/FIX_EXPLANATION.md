# Fix Explanation

## Bug

`WKHTTPCookieStore.setCookie(_:)` writes cookies into the current NetworkProcess
storage session. When the app is backgrounded and the NetworkProcess is killed,
the recreated NetworkProcess can start without the cookies that were previously
set through the API. The next top-level navigation or same-origin fetch can
therefore send no `Cookie` header even though the app did not delete the cookie.

This affects API-set cookies generally, not just cookies without `Max-Age` or
`Expires`. Persistent storage alone is not enough for this failure class because
the recreated NetworkProcess needs an authoritative UIProcess-side source of
the API cookie mutations to replay before the first request. In nonpersistent
stores there is no disk source for those cookies, and in persistent stores disk
persistence does not make the first recreated-session request reliably see the
API-set state.

## Fix

The patch makes `WebsiteDataStore` track API-set cookie changes in the
UIProcess:

- Valid API-set cookies are retained as isolated `WebCore::Cookie` copies.
- Expired/deleted API-set cookies are represented as tombstones so stale cookies
  are not resurrected after a NetworkProcess restart.
- Time-based website data removal prunes tracked API-set cookies by cookie
  creation time after NetworkProcess deletion completes.
- Hostname/data-record website data removal prunes tracked API-set cookies
  against the current NetworkProcess cookie jar after deletion, avoiding
  UIProcess-side guesses about backend domain matching. If no NetworkProcess
  exists, hostname pruning falls back to normalized ASCII-lowercase domains.
- The UIProcess observes cookie changes only while API-set cookie state exists,
  and synchronizes that state with current NetworkProcess cookies before
  forwarding cookie-change notifications.

When a NetworkProcess/session is created, the UIProcess includes the API-set
cookie changes in `NetworkSessionCreationParameters`. The NetworkProcess applies
those cookies to the new `NetworkStorageSession` before setting the cookie
version, so the first request after restart sees the same cookie state.

The patch also makes cookie-change observation reference-counted per session in
`WebCookieManager`, so multiple callers can observe without accidentally
stopping another observer.

For background `cookies()` reply queues, synchronization is scheduled back onto
the main run loop by session ID. The returned cookie vector stays on the caller's
reply queue and is not moved through the main thread just to update tracking
state.

## No New Public API

The fix does not add public API. It reuses the existing
`WKWebsiteDataStore.httpCookieStore` behavior and existing cookie deletion paths.

## Regression Tests

The patch adds focused `WKHTTPCookieStore` API tests for:

- default persistent store, Max-Age API cookie, top-level reload after backgrounded NetworkProcess kill
- default persistent store, no-expiry API cookie, top-level reload after backgrounded NetworkProcess kill
- default persistent store, Max-Age API cookie, same-origin fetch after backgrounded NetworkProcess kill
- default persistent store, no-expiry API cookie, same-origin fetch after backgrounded NetworkProcess kill
- nonpersistent store, Max-Age API cookie, top-level reload after backgrounded NetworkProcess kill
- nonpersistent store, no-expiry API cookie, top-level reload after backgrounded NetworkProcess kill
- nonpersistent store, Max-Age API cookie, same-origin fetch after backgrounded NetworkProcess kill
- nonpersistent store, no-expiry API cookie, same-origin fetch after backgrounded NetworkProcess kill
- script deletion tombstones after NetworkProcess restart
- `removeData` pruning after NetworkProcess restart
- duplicate API `deleteCookie` after NetworkProcess restart
- delete-then-set and overwrite cases after NetworkProcess restart

Each test fails if the server-observed `Cookie` header does not contain the
expected API-set cookie, or if a deleted cookie is resurrected.
