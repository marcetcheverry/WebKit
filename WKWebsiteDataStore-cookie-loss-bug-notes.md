# WKWebsiteDataStore API-set cookie loss bug report notes

This file is structured for WebKit Bugzilla and follows the WebKit guidance to
provide specific versions, exact reproduction steps, expected and actual
results, and an attached reduced test case instead of a hosted repro.

WebKit references:

- https://webkit.org/bug-report-guidelines/
- https://webkit.org/test-case-reduction/
- https://docs.webkit.org/Build%20%26%20Debug/Tests.html

Local environment used for this reduction:

- WebKit checkout: `8927dd95e82b71c4a0820358d5734bb7bf038ef3`
- macOS: `26.4.1` build `25E253`
- Xcode: `26.4.1` build `17E202`
- Simulator used for direct validation: `Managed 0`, iPhone 12,
  `5A76965A-F22F-41FE-839F-4BC3E938C9AF`

Attach this patch to Bugzilla:

- `WKWebsiteDataStore-api-cookie-network-process-restart.patch`

Reduced test file:

- `Tools/TestWebKitAPI/Tests/WebKit/WKWebView/WKHTTPCookieStore.mm`

The patch adds sixteen focused tests. The first eight prove the reported
top-level reload and same-origin `fetch` failures for both persistent and
non-persistent website data stores, with both Max-Age API cookies and cookies
that have no Max-Age/Expires metadata. The remaining eight cover reviewer-grade
mutation and data-removal edges so the fix does not blindly replay stale
API-set cookie state after script or `WKWebsiteDataStore` APIs change the
cookie jar.

- `WKHTTPCookieStore.DefaultStoreAPICookieReloadAfterBackgroundedNetworkProcessCrash`
- `WKHTTPCookieStore.DefaultStoreAPICookieNoExpiresReloadAfterBackgroundedNetworkProcessCrash`
- `WKHTTPCookieStore.DefaultStoreAPICookieFetchAfterBackgroundedNetworkProcessCrash`
- `WKHTTPCookieStore.DefaultStoreAPICookieNoExpiresFetchAfterBackgroundedNetworkProcessCrash`
- `WKHTTPCookieStore.NonPersistentStoreAPICookieReloadAfterBackgroundedNetworkProcessCrash`
- `WKHTTPCookieStore.NonPersistentStoreAPICookieNoExpiresReloadAfterBackgroundedNetworkProcessCrash`
- `WKHTTPCookieStore.NonPersistentStoreAPICookieFetchAfterBackgroundedNetworkProcessCrash`
- `WKHTTPCookieStore.NonPersistentStoreAPICookieNoExpiresFetchAfterBackgroundedNetworkProcessCrash`
- `WKHTTPCookieStore.DefaultStoreAPICookieScriptDeleteDoesNotResurrectAfterBackgroundedNetworkProcessCrash`
- `WKHTTPCookieStore.DefaultStoreAPICookieRemoveDataDoesNotResurrectAfterBackgroundedNetworkProcessCrash`
- `WKHTTPCookieStore.DefaultStoreAPICookieDuplicateDeleteAfterBackgroundedNetworkProcessCrashDoesNotResurrect`
- `WKHTTPCookieStore.DefaultStoreAPICookieScriptDeleteThenSetSurvivesBackgroundedNetworkProcessCrash`
- `WKHTTPCookieStore.DefaultStoreAPICookieScriptOverwriteSurvivesBackgroundedNetworkProcessCrash`
- `WKHTTPCookieStore.NonPersistentStoreAPICookieScriptDeleteDoesNotResurrectAfterBackgroundedNetworkProcessCrash`
- `WKHTTPCookieStore.NonPersistentStoreAPICookieRemoveDataDoesNotResurrectAfterBackgroundedNetworkProcessCrash`
- `WKHTTPCookieStore.NonPersistentStoreAPICookieScriptOverwriteSurvivesBackgroundedNetworkProcessCrash`

These tests intentionally do not include App-Bound Domains variants. App-Bound
Domains are not part of the failure: the same loss occurs with and without that
configuration.

## Shared reduced setup

All tests use a local HTTPS `HTTPServer` and set the cookie through
`WKWebsiteDataStore.httpCookieStore.setCookie`. The cookie is not server-set;
there is no `Set-Cookie` response header involved.

Max-Age cookie properties:

- `NSHTTPCookiePath: /`
- `NSHTTPCookieName: at`
- `NSHTTPCookieValue: AccessTokenValue`
- `NSHTTPCookieDomain: 127.0.0.1`
- `NSHTTPCookieSecure: YES`
- `NSHTTPCookieMaximumAge: 2592000`
- `HttpOnly: YES`
- no explicit `NSHTTPCookieExpires`

The app code path being modeled sets `NSHTTPCookieMaximumAge` but does not set
`NSHTTPCookieExpires`. That still creates a persistent `NSHTTPCookie` in
Foundation: `expiresDate` is populated and `isSessionOnly` is false. This
reduction keeps the same shape, using `MaximumAge` instead of an explicit
`Expires` property.

The reduced tests also include a no-expiry variant that omits both
`NSHTTPCookieMaximumAge` and `NSHTTPCookieExpires`. That is not the production
token shape; it is included to prove the NetworkProcess handoff bug is not
tied to cookie lifetime metadata.

The tests use `127.0.0.1` because WebKit API tests normally use the in-process
`HTTPServer` helper. The failure is not testing loopback-domain matching. Each
reload test first proves the cookie is valid for the URL by asserting that the
initial top-level request includes:

```text
Cookie: at=AccessTokenValue
```

The mutation tests use the same API-set cookie but make it script-visible
instead of `HttpOnly`, because the test must model `document.cookie` deleting
or overwriting a cookie that originally came from `WKHTTPCookieStore`.

The fetch tests load a same-origin document using the HTTP server URL as the
base URL without making a pre-crash server request. That makes the first real
server request after NetworkProcess replacement be the `fetch` itself.

## Bug 1: default persistent store

Suggested summary:

```text
WKHTTPCookieStore API-set cookie in default WKWebsiteDataStore is missing after backgrounded NetworkProcess termination
```

Suggested component:

Use `New Bugs` unless WebKit triage prefers a WebKit API, storage, or networking
component.

Reduced tests:

```text
WKHTTPCookieStore.DefaultStoreAPICookieReloadAfterBackgroundedNetworkProcessCrash
WKHTTPCookieStore.DefaultStoreAPICookieNoExpiresReloadAfterBackgroundedNetworkProcessCrash
WKHTTPCookieStore.DefaultStoreAPICookieFetchAfterBackgroundedNetworkProcessCrash
WKHTTPCookieStore.DefaultStoreAPICookieNoExpiresFetchAfterBackgroundedNetworkProcessCrash
WKHTTPCookieStore.DefaultStoreAPICookieScriptDeleteDoesNotResurrectAfterBackgroundedNetworkProcessCrash
WKHTTPCookieStore.DefaultStoreAPICookieRemoveDataDoesNotResurrectAfterBackgroundedNetworkProcessCrash
WKHTTPCookieStore.DefaultStoreAPICookieDuplicateDeleteAfterBackgroundedNetworkProcessCrashDoesNotResurrect
WKHTTPCookieStore.DefaultStoreAPICookieScriptDeleteThenSetSurvivesBackgroundedNetworkProcessCrash
WKHTTPCookieStore.DefaultStoreAPICookieScriptOverwriteSurvivesBackgroundedNetworkProcessCrash
```

Steps to reproduce:

1. Use `WKWebsiteDataStore.defaultDataStore`.
2. Clear cookies in that data store.
3. Set `at=AccessTokenValue` through `dataStore.httpCookieStore.setCookie`.
4. For the reload variant, load a same-origin HTTPS page in a `WKWebView` and
   verify the initial top-level request has `Cookie: at=AccessTokenValue`.
5. For the fetch variant, load a same-origin document with the HTTPS server URL
   as its base URL without making a network request to the server.
6. Call `[dataStore _synthesizeAppIsBackground:YES]`.
7. Kill the data store's NetworkProcess with `SIGKILL`.
8. Wait for the NetworkProcess identifier to change.
9. Call `[dataStore _synthesizeAppIsBackground:NO]`.
10. Reload the `WKWebView`, or issue same-origin
    `fetch('/after-network-process-crash', { credentials: 'include' })` from
    the already-loaded page.
11. Repeat the same scenario once more in the same test process.

Expected result:

Each reload or fetch finishes and the server receives the second request with:

```text
Cookie: at=AccessTokenValue
```

Actual result on the affected build:

The second request reaches the server without the API-set cookie. In the
reduced tests this fails at the shared cookie-header check:

```cpp
EXPECT_TRUE(containsAccessTokenCookie) << cookiesUTF8.data();
```

Observed locally before the fix:

```text
server.lastRequestCookies() == ""
```

Why the persistent-store case matters:

This is not just a non-persistent storage issue. A clean default store can
survive the first NetworkProcess replacement, so the reduced persistent-store
test runs the same sequence twice in one process. That matches a long-lived app
session: the app goes to the background, the NetworkProcess is terminated later,
the app returns, and the first top-level reload can be sent without the
API-set cookie.

Additional persistent-store edge covered by the patch:

1. Set `at=AccessTokenValue` through `WKHTTPCookieStore`.
2. Delete it through `document.cookie = 'at=; Max-Age=0; Path=/; Secure'`.
3. Verify `getAllCookies` no longer contains the API-set value.
4. Kill the backgrounded NetworkProcess.
5. Load again and verify the old API-set value does not come back.

There is also a persistent-store delete-then-set variant. It deletes the
API-set cookie, sets `at=ServerValue` through script, kills the backgrounded
NetworkProcess, and verifies the replacement process sends `at=ServerValue`
rather than resurrecting or replaying a stale `at=AccessTokenValue` tombstone.

The persistent-store `removeData` variant clears cookies through
`WKWebsiteDataStore`, kills the backgrounded NetworkProcess, and verifies the
replacement process does not replay the removed API-set value.

## Bug 2: non-persistent store

Suggested summary:

```text
WKHTTPCookieStore API-set cookie in nonPersistent WKWebsiteDataStore is missing after backgrounded NetworkProcess termination
```

Suggested component:

Use `New Bugs` unless WebKit triage prefers a WebKit API, storage, or networking
component.

Reduced tests:

```text
WKHTTPCookieStore.NonPersistentStoreAPICookieReloadAfterBackgroundedNetworkProcessCrash
WKHTTPCookieStore.NonPersistentStoreAPICookieNoExpiresReloadAfterBackgroundedNetworkProcessCrash
WKHTTPCookieStore.NonPersistentStoreAPICookieFetchAfterBackgroundedNetworkProcessCrash
WKHTTPCookieStore.NonPersistentStoreAPICookieNoExpiresFetchAfterBackgroundedNetworkProcessCrash
WKHTTPCookieStore.NonPersistentStoreAPICookieScriptDeleteDoesNotResurrectAfterBackgroundedNetworkProcessCrash
WKHTTPCookieStore.NonPersistentStoreAPICookieRemoveDataDoesNotResurrectAfterBackgroundedNetworkProcessCrash
WKHTTPCookieStore.NonPersistentStoreAPICookieScriptOverwriteSurvivesBackgroundedNetworkProcessCrash
```

Steps to reproduce:

1. Use `WKWebsiteDataStore.nonPersistentDataStore`.
2. Clear cookies in that data store.
3. Set `at=AccessTokenValue` through `dataStore.httpCookieStore.setCookie`.
4. For the reload variant, load a same-origin HTTPS page in a `WKWebView` and
   verify the initial top-level request has `Cookie: at=AccessTokenValue`.
5. For the fetch variant, load a same-origin document with the HTTPS server URL
   as its base URL without making a network request to the server.
6. Call `[dataStore _synthesizeAppIsBackground:YES]`.
7. Kill the data store's NetworkProcess with `SIGKILL`.
8. Wait for the NetworkProcess identifier to change.
9. Call `[dataStore _synthesizeAppIsBackground:NO]`.
10. Reload the `WKWebView`, or issue same-origin
    `fetch('/after-network-process-crash', { credentials: 'include' })` from
    the already-loaded page.

Expected result:

The reload or fetch finishes and the server receives the second request with:

```text
Cookie: at=AccessTokenValue
```

Actual result on the affected build:

The second request reaches the server without the API-set cookie. In the
reduced tests this fails at the shared cookie-header check:

```cpp
EXPECT_TRUE(containsAccessTokenCookie) << cookiesUTF8.data();
```

Observed locally before the fix:

```text
server.lastRequestCookies() == ""
```

Why the non-persistent-store case matters:

There is no disk-backed cookie jar to recover from. The cookie was set through
the WebKit API into the old NetworkProcess, and after that process is replaced
the new NetworkProcess does not have the API-set cookie unless the UIProcess
re-sends it.

The non-persistent mutation tests cover the cases that remain tied to the
original API-set cookie key:

- If script deletes the API-set cookie, the replacement process must not replay
  the deleted API-set value.
- If script overwrites the API-set cookie before process replacement, the
  replacement process must replay the current value, not the original API value.
- If `WKWebsiteDataStore` removes cookie data before process replacement, the
  replacement process must not replay the removed API-set value.

## Root cause found in WebKit

The bug is in the replacement-NetworkProcess state handoff for cookies set via
`WKHTTPCookieStore`.

`WebsiteDataStore::setCookies` increments `m_cookiesVersion` and sends the
cookie to the current NetworkProcess, but the UIProcess previously did not keep
a copy of the API-set cookie values.

When a replacement NetworkProcess is created, `WebsiteDataStore::parameters`
passes only the cookie version:

```cpp
networkSessionParameters.cookiesVersion = cookiesVersion();
```

`NetworkProcess::addStorageSession` then marks the new `NetworkStorageSession`
as having that cookie version. For a subsequent page load, `WebPageProxy` sets
`loadParameters.requiredCookiesVersion` to the data store's cookie version.
Subresource loads such as `fetch` use the same storage session cookie jar. The
NetworkProcess sees that its storage session has already reached the required
version, so the request is allowed to proceed.

The problem is that the replacement NetworkProcess has the version but not the
API-set cookie value. The request is therefore not blocked for cookie sync, and
it can go out with an empty `Cookie` header.

## Fix represented by the patch

The patch keeps a UIProcess shadow copy of cookies set through
`WKHTTPCookieStore`:

- `WebsiteDataStore::setCookies` records non-expired API-set cookies.
- `WebsiteDataStore::parameters` includes those cookies and deletion tombstones
  in `NetworkSessionCreationParameters::apiSetCookieChanges`; building launch
  parameters does not mutate the UIProcess cookie shadow.
- `NetworkProcess::addStorageSession` installs the API-set cookies into the new
  `NetworkStorageSession` before marking the session with the current cookie
  version.
- `HTTPCookieStore` deletion paths remove matching cookies from the UIProcess
  shadow copy so stale API-set cookies are not resurrected in a future
  NetworkProcess.
- `WKWebsiteDataStore` cookie data-removal paths resynchronize the shadow copy
  from the NetworkProcess cookie jar after deletion, so the shadow tracks the
  actual remaining cookies instead of guessing from cookie creation time.
- Deleted API-set cookies are represented as expired cookie tombstones so a
  stale default-store disk copy cannot come back after a NetworkProcess crash.
- Cookie-change observation is reference-counted in `WebCookieManager` so the
  internal API-cookie observer does not stomp public `WKHTTPCookieStore`
  observers, and public observer registration does not stop internal tracking.
- `WebsiteDataStore::cookiesDidChange` synchronizes the API-cookie shadow from
  the current cookie jar before notifying public observers. This prevents a
  later NetworkProcess from replaying an old API-set value after script/server
  code has deleted or overwritten the cookie.
- Cookie identity includes name, domain, path, and partition key.
- Hostname cleanup treats `example.com` and `.example.com` as matching domain
  forms for the internal API-cookie shadow.

The fetch tests keep a `TestNavigationDelegate` with `allowAnyTLSCertificate`
installed while the fetch runs. Without that delegate, the local HTTPS test
server's certificate challenge is not answered after NetworkProcess
replacement, and the fetch fails with `TypeError: Load failed` before the
cookie behavior is tested. Keeping the delegate alive makes the test assert the
intended behavior: the second network request must include the API-set cookie.

## Validation

Build command run locally after the final patch shape:

```sh
Tools/Scripts/build-webkit --release --ios-simulator
```

Observed result:

```text
WebKit is now built.
```

Focused WebKit harness command run locally:

```sh
Tools/Scripts/run-api-tests --release --ios-simulator --no-build --child-processes=1 \
  WKHTTPCookieStore.DefaultStoreAPICookieReloadAfterBackgroundedNetworkProcessCrash \
  WKHTTPCookieStore.DefaultStoreAPICookieNoExpiresReloadAfterBackgroundedNetworkProcessCrash \
  WKHTTPCookieStore.DefaultStoreAPICookieFetchAfterBackgroundedNetworkProcessCrash \
  WKHTTPCookieStore.DefaultStoreAPICookieNoExpiresFetchAfterBackgroundedNetworkProcessCrash \
  WKHTTPCookieStore.NonPersistentStoreAPICookieReloadAfterBackgroundedNetworkProcessCrash \
  WKHTTPCookieStore.NonPersistentStoreAPICookieNoExpiresReloadAfterBackgroundedNetworkProcessCrash \
  WKHTTPCookieStore.NonPersistentStoreAPICookieFetchAfterBackgroundedNetworkProcessCrash \
  WKHTTPCookieStore.NonPersistentStoreAPICookieNoExpiresFetchAfterBackgroundedNetworkProcessCrash \
  WKHTTPCookieStore.DefaultStoreAPICookieScriptDeleteDoesNotResurrectAfterBackgroundedNetworkProcessCrash \
  WKHTTPCookieStore.DefaultStoreAPICookieRemoveDataDoesNotResurrectAfterBackgroundedNetworkProcessCrash \
  WKHTTPCookieStore.DefaultStoreAPICookieDuplicateDeleteAfterBackgroundedNetworkProcessCrashDoesNotResurrect \
  WKHTTPCookieStore.DefaultStoreAPICookieScriptDeleteThenSetSurvivesBackgroundedNetworkProcessCrash \
  WKHTTPCookieStore.DefaultStoreAPICookieScriptOverwriteSurvivesBackgroundedNetworkProcessCrash \
  WKHTTPCookieStore.NonPersistentStoreAPICookieScriptDeleteDoesNotResurrectAfterBackgroundedNetworkProcessCrash \
  WKHTTPCookieStore.NonPersistentStoreAPICookieRemoveDataDoesNotResurrectAfterBackgroundedNetworkProcessCrash \
  WKHTTPCookieStore.NonPersistentStoreAPICookieScriptOverwriteSurvivesBackgroundedNetworkProcessCrash
```

Observed result after the fix:

```text
Ran 16 tests of 16 with 16 successful
All tests successfully passed!
```

The focused command also completed all 10 requested iterations, for 160 focused
test executions, with no failures.

Patch-local style and whitespace checks:

```sh
git diff --check
Tools/Scripts/check-webkit-style --diff-files
```

Observed result:

```text
git diff --check produced no output.
Total errors found: 0 in 11 files
```

Related `WKHTTPCookieStore` suite command run locally:

```sh
Tools/Scripts/run-api-tests --release --ios-simulator --no-build --child-processes=1 WKHTTPCookieStore
```

Observed result:

```text
Ran 37 tests of 37 with 37 successful
All tests successfully passed!
```

Related `WKWebsiteDataStore` suite command run locally:

```sh
Tools/Scripts/run-api-tests --release --ios-simulator --no-build --child-processes=1 WKWebsiteDataStore
```

Observed result:

```text
Ran 28 tests of 28 with 28 successful
All tests successfully passed!
```
