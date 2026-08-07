# Bug report: persistent cookies can be lost after NetworkProcess crash

## Summary

Persistent cookies can be missing from a later `WKWebView` request if the WebKit
NetworkProcess is killed before CFNetwork's internal delayed cookie write
finishes.

This affects cookies set through the public `WKHTTPCookieStore.setCookie(_:)`
API and cookies set by HTTP server responses. The affected cookies are
persistent cookies (`Max-Age` / `Expires`). The cookie is accepted by the current
NetworkProcess, but it does not appear to be durably saved until CFNetwork's
delayed write succeeds. From local investigation, that delayed write appears to
be an internal CFNetwork timer in the roughly 2-to-10 second range. If the
NetworkProcess dies before that write completes, the replacement NetworkProcess
can reload stale persistent cookie state and omit the cookie from the next
top-level load or same-origin fetch.

## Expected behavior

After a persistent cookie is accepted through either
`WKHTTPCookieStore.setCookie(_:)` or an HTTP `Set-Cookie` response, a later
navigation using the same `WKWebsiteDataStore.default()` should include that
cookie, even if the WebKit NetworkProcess is relaunched in between.

## Actual behavior

If the NetworkProcess is killed before CFNetwork's delayed persistent-cookie
write succeeds, the next navigation can omit the cookie. Waiting long enough for
the internal CFNetwork write to complete makes the failure disappear, which
points to a delayed persistence/write timing issue rather than cookie validation
or request-matching behavior.

## Why this matters

Public iOS apps commonly use `WKHTTPCookieStore` to bridge native authentication
state into a `WKWebView`. The app has no public API to force WebKit/CFNetwork to
flush the cookie store to disk. Treating the API completion as success can leave
the app with a missing session/auth cookie after a NetworkProcess crash.

The issue is not limited to native/API-owned cookies. Cookies delivered by HTTP
responses can also be lost if the NetworkProcess dies before the same underlying
CFNetwork persistent-store write succeeds.

## Reproduction with API tests

This branch adds persistent-cookie tests in:

```text
Tools/TestWebKitAPI/Tests/WebKit/WKWebView/WKHTTPCookieStore.mm
```

The relevant tests exercise `WKWebsiteDataStore.defaultDataStore` persistent
cookies with `Max-Age`, NetworkProcess termination, and a subsequent top-level
load or fetch that must include the cookie.

Run the persistent cookie crash tests with:

```sh
cat >/tmp/default-persistent-cookie-crash-tests.txt <<'EOF_TESTS'
TestWebKitAPI.WKHTTPCookieStore.DefaultStoreAPICookieReloadAfterNetworkProcessCrash
TestWebKitAPI.WKHTTPCookieStore.DefaultStoreAPICookieFetchAfterNetworkProcessCrash
TestWebKitAPI.WKHTTPCookieStore.DefaultStoreAPICookieScriptDeleteDoesNotResurrectAfterNetworkProcessCrash
TestWebKitAPI.WKHTTPCookieStore.DefaultStoreAPICookieDuplicateDeleteAfterNetworkProcessCrashDoesNotResurrect
TestWebKitAPI.WKHTTPCookieStore.DefaultStoreAPICookieScriptDeleteThenSetSurvivesNetworkProcessCrash
TestWebKitAPI.WKHTTPCookieStore.DefaultStoreAPICookieScriptOverwriteSurvivesNetworkProcessCrash
EOF_TESTS

Tools/Scripts/run-api-tests \
  --ios-simulator \
  --release \
  --no-build \
  --run-singly \
  --test-list /tmp/default-persistent-cookie-crash-tests.txt
```

On an unpatched/vanilla WebKit build, the persistent tests currently reproduce
multiple failures. Timing-sensitive runs further support the CFNetwork delayed
persistent-cookie write hypothesis: a 1-second wait before killing the
NetworkProcess is still below the observed CFNetwork lower-bound sync timer,
and an 11-second wait is beyond the observed upper-bound sync timer and made the
persistent-cookie crash tests pass. From prior Hopper analysis of the simulator
CFNetwork binary, this appears to correspond to CFNetwork's private `HTTPCookieStorage` /
`DiskCookieStorage` sync scheduling path (`syncStorageWithCompletionLocked` /
`wantsSyncTimer`), with writes coalesced into an approximately 2-to-10 second
window.

Local timing results for the persistent default-store tests:

| Delay before NetworkProcess kill | Result |
| --- | --- |
| 1 second | 0 passed / 6 failed |
| 11 seconds | 6 passed / 0 failed |

In the 1-second run, the top-level reload and same-origin fetch survival tests
failed after setting the cookie immediately before killing the NetworkProcess.
The script/API deletion and overwrite tests also failed after first forcing the
old cookie to disk, mutating it, then killing the NetworkProcess before the
mutation's delayed write could complete. The 11-second result is the important
durability signal because it waits beyond the observed CFNetwork coalescing
window.

## Reproduction with the public API demo app

A standalone iOS simulator app is included at:

```text
ManualTests/ios/PublicAPICookieLossRepro
```

The default reproduction path uses public APIs only:

- `WKWebView`
- `WKWebsiteDataStore.default()` / `.nonPersistent()`
- `WKHTTPCookieStore.setCookie`, `getAllCookies`, and `delete`
- `Network.framework` for a local `127.0.0.1` HTTP server

The app also has an optional `Force Flush (SPI)` switch that calls the private
`WKHTTPCookieStore` `_flushCookiesToDiskWithCompletionHandler:` SPI after API
set/delete completion. This is for diagnosis of the suspected delayed flush
timing issue, not for App Store app use. It is not a complete workaround for
HTTP server-set cookies because the app does not get a public callback every
time web content or a server response mutates the cookie store.

The app also has an optional `Flush Hack (cookie policy)` switch. This uses
public API only on iOS 17+, but intentionally abuses
`WKHTTPCookieStore.getCookiePolicy` followed by `setCookiePolicy` with the same
policy. Current WebKit routes the cookie-policy setter through
`NSHTTPCookieStorage _saveCookies` before completion. This is a diagnostic hack,
not a documented flush guarantee.

The app also has an optional `Flush Hack (removeData)` switch. This uses public
API only, but intentionally abuses
`WKWebsiteDataStore.removeData(ofTypes: [WKWebsiteDataTypeCookies], modifiedSince: futureDate)`
after API set/delete completion. Current WebKit routes that cookie-removal path
through `NSHTTPCookieStorage _saveCookies` before completion, and the future date
is intended to remove no current cookies. This is a diagnostic hack, not a
documented flush guarantee.

Build, install, and launch on a booted simulator:

```sh
ManualTests/ios/PublicAPICookieLossRepro/Scripts/build-install-run.sh booted
```

Then:

1. Leave `Store` as `Default`.
2. Leave `Force Flush (SPI)`, `Flush Hack (cookie policy)`, and
   `Flush Hack (removeData)` off for the vanilla reproduction.
3. Tap `Set + Load`.
4. Confirm the request log includes `at=AccessTokenValue`. The server response
   also sets `server-cookie=ServerCookieValue`.
5. To observe CFNetwork's internal cookie-file writes and deletes while using
   the simulator app, run this in another terminal:

   ```sh
   ManualTests/ios/PublicAPICookieLossRepro/Scripts/watch-cookie-files.sh booted
   ```

   This can help time the NetworkProcess kill before the delayed persistent
   write completes.
6. Kill the simulator NetworkProcess before CFNetwork's delayed write or delete has
   completed:

   ```sh
   ManualTests/ios/PublicAPICookieLossRepro/Scripts/kill-sim-network-process.sh booted
   ```

7. Tap `Reload` or `fetch`.
8. A large red `FAIL` means the top-level request did not include the expected
   API-set cookie. The request log can also be used to check whether the
   server-set `server-cookie` survived.
9. You can examine all of the cookies through the app as well, a simple test of clearing the cookies,
   setting the `at`, and killing the network process immediately (before 2 seconds), will show you the cookie is missing
   once the process restarts.

The app also includes:

- `Force Flush (SPI)`: forces a private WebKit cookie flush after API set/delete
  completion before continuing.
- `Flush Hack (cookie policy)`: gets the active cookie policy and sets the same
  policy back. Current WebKit saves cookies before completing that setter.
- `Flush Hack (removeData)`: forces the public website-data cookie removal path
  with a future `modifiedSince` date, which currently saves cookies before
  completion while intending to delete nothing.
- `Show Cookies`: shows cookies currently visible through the active
  `WKHTTPCookieStore`, filtered to the local server host.
- `Delete Cookies`: deletes all cookies returned by the active
  `WKHTTPCookieStore` without reloading, so the server does not immediately
  recreate its test cookie.
- A server-set persistent cookie named `server-cookie`, to verify that HTTP
  response cookies can hit the same NetworkProcess-death-before-flush failure.

## Optional simulator cookie-file watch

The helper below finds the app container and likely simulator cookie locations,
then polls for cookie-like file creations/writes/deletes:

```sh
ManualTests/ios/PublicAPICookieLossRepro/Scripts/watch-cookie-files.sh booted
```

This is for simulator diagnosis only; a public iOS app cannot rely on the cookie
file path or watch WebKit's backing cookie file.

## Implementation direction

A clean WebKit fix should preserve the NetworkProcess/CFNetwork cookie store as
the source of truth. The safest architectural fix is for persistent
cookie mutations to be durable before WebKit treats them as safely installed, or
for WebKit to move durability outside the crash-prone NetworkProcess. Relying on
CFNetwork's internal delayed 2-to-10 second write timer leaves a window where a
NetworkProcess crash can lose accepted persistent cookies.

Possible solutions or mitigations considered:

1. Expose a public `WKHTTPCookieStore` flush API.
   - This would let apps force durability after setting cookies through the
     public API.
   - There is precedent in Android's Chromium-backed WebView API:
     `android.webkit.CookieManager.flush()` is a public API documented to write
     currently accessible cookies to persistent storage and block until done:
     https://developer.android.com/reference/android/webkit/CookieManager#flush()
   - It would not fully solve cookie loss for cookies set by web content or HTTP
     server responses, because the app may not know when those cookies changed
     or when to flush.
2. Make `WKHTTPCookieStore` mutation completions wait for a cookie save.
   - `setCookie`, `setCookies`, and `deleteCookie` could call through the
     existing NetworkProcess cookie save path before invoking their completion
     handlers for persistent stores.
   - This would make the public API completion mean the mutation is durably
     written, rather than only accepted by the current NetworkProcess.
   - This matches the stronger behavior already used by the website-data cookie
     removal path, which calls `NSHTTPCookieStorage _saveCookies` before
     completing.
   - This would directly fix native/API-owned cookie mutations. To fully cover
     HTTP server-set or web-content-set cookies, WebKit would need an equivalent
     save policy for those mutation paths too.
3. Notify the app when the NetworkProcess crashes or is relaunched.
   - For example, WebKit could forward this through an existing app-visible
     process-termination signal, or expose a specific NetworkProcess termination
     callback.
   - This would at least let apps recreate native/API-owned cookies before the
     next reload or request.
   - It would still be a workaround, not true integrity, and would not recover
     arbitrary cookies that only web content or HTTP servers knew how to set.
4. Keep a crash-recovery journal in the UIProcess for API cookie mutations.
   - The journal should be pending recovery metadata, not a second canonical
     cookie database.
   - This could help replay `WKHTTPCookieStore` mutations into a replacement
     NetworkProcess.
   - It would not help cookies set by web content or HTTP server responses,
     because those changes do not originate from the public API call site.
5. Move cookie durability/integrity out of the NetworkProcess.
   - If the NetworkProcess is expected to crash, be killed, or be relaunched,
     WebKit could use a separate cookie-integrity owner/process or service that
     survives NetworkProcess replacement.
   - The NetworkProcess would remain the networking client of that service
     rather than the sole owner of volatile cookie state.
   - This is likely the cleanest architectural answer if both API-set cookies
     and web-set cookies must survive NetworkProcess death consistently.
