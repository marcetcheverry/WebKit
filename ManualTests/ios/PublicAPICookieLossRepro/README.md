# Public API Cookie Loss Repro

This is a standalone iOS simulator app that reproduces a `WKHTTPCookieStore`
persistent-cookie timing issue. The default reproduction path uses public APIs only:

- `WKWebView`
- `WKWebsiteDataStore.default()` and `.nonPersistent()`
- `WKHTTPCookieStore.setCookie(_:)`, `getAllCookies`, and `delete(_:)`
- `HTTPCookie` values passed to WebKit APIs
- `Network.framework` for an in-app loopback HTTP server

The optional `Force Flush (SPI)` switch intentionally calls private WebKit SPI
for diagnosis only. The optional `Flush Hack (cookie policy)` and
`Flush Hack (removeData)` switches use only public API, but intentionally abuse
current WebKit implementation details to tickle cookie-save paths.

The app is intended to reproduce a shipping-WebKit behavior where a persistent
cookie set through `WKHTTPCookieStore` can be absent from a later top-level HTTP
request after the WebKit NetworkProcess is killed shortly after the cookie mutation.
See `BUG_REPORT.md` for the full bug report and API test commands.

## Run

Boot a simulator, then:

```sh
cd ManualTests/ios/PublicAPICookieLossRepro
Scripts/build-install-run.sh booted
```

In the app:

1. Leave `Store` as `Default`.
2. Leave `Force Flush (SPI)`, `Flush Hack (cookie policy)`, and
   `Flush Hack (removeData)` off for the vanilla reproduction. Turn one on to
   test that mitigation.
3. Tap `Set + Load` to repeat the probe. The app also runs `Set + Load`
   automatically once at launch when the local server is ready.
4. Confirm the large verdict label says `PASS` and the status says the
   top-level request included `at=AccessTokenValue`.
5. From the Mac, run:

```sh
ManualTests/ios/PublicAPICookieLossRepro/Scripts/kill-sim-network-process.sh booted
```

6. Tap `Reload`.
7. Check the large verdict label. A red `FAIL` means the `/probe` top-level
   request did not include `at=AccessTokenValue`.

## Controls

- `Store`: chooses `WKWebsiteDataStore.default()` or `.nonPersistent()` for new
  web views. Tap `Recreate` after changing it.
- `Force Flush (SPI)`: after API set/delete completion, calls the private
  `WKHTTPCookieStore` `_flushCookiesToDiskWithCompletionHandler:` SPI before
  continuing. Leave this off to reproduce the bug; turn it on to test whether
  forcing a disk flush avoids the timing issue.
- `Flush Hack (cookie policy)`: after API set/delete completion, calls
  `WKHTTPCookieStore.getCookiePolicy` and then sets the same policy back with
  `setCookiePolicy`. Current WebKit saves cookies while setting the cookie
  accept policy. This requires iOS 17+ and is not a documented flush guarantee.
- `Flush Hack (removeData)`: after API set/delete completion, calls
  `WKWebsiteDataStore.removeData(ofTypes: [WKWebsiteDataTypeCookies],
  modifiedSince: futureDate)`. Current WebKit routes this through a cookie
  deletion path that calls `_saveCookies` before completion; the future date is
  intended to remove no current cookies. This is a public-API diagnostic hack,
  not a documented flush guarantee.
- `Set + Load`: sets a persistent `at=AccessTokenValue` cookie through
  `WKHTTPCookieStore.setCookie` and then loads `/probe`.
- `Reload`: reloads `/probe` without setting the API cookie again.
- `Fetch`: runs a same-origin `fetch('/fetch')` from the loaded page.
- `Delete Cookies`: deletes all cookies returned by the active
  `WKHTTPCookieStore` and intentionally does not reload afterward.
- `Show Cookies`: opens a cookie viewer for the active `WKHTTPCookieStore`,
  filtered to the local server host.
- `Clear Log`: clears the request log and request verdict state.

The local HTTP server also sends this persistent cookie on responses:

```http
Set-Cookie: server-cookie=ServerCookieValue; Path=/; Max-Age=86400; SameSite=Lax
```

This helps compare server-set cookie behavior with API-set cookie behavior.

## Scripts

Build/install/launch:

```sh
ManualTests/ios/PublicAPICookieLossRepro/Scripts/build-install-run.sh booted
```

Kill the simulator NetworkProcess:

```sh
ManualTests/ios/PublicAPICookieLossRepro/Scripts/kill-sim-network-process.sh booted
```

Watch likely simulator cookie files for writes:

```sh
ManualTests/ios/PublicAPICookieLossRepro/Scripts/watch-cookie-files.sh booted
```

Print discovered cookie files once:

```sh
ManualTests/ios/PublicAPICookieLossRepro/Scripts/watch-cookie-files.sh --once booted
```

## Launch arguments

When launching through `Tools/Scripts/run-webkit-app`, the app accepts:

- `--persistent`
- `--nonpersistent`
- `--auto-fetch`

`--auto-fetch` runs the same-origin fetch probe after each completed top-level
navigation, including manual reloads after a NetworkProcess kill.

## Notes

The server binds to `127.0.0.1` inside the simulator and logs every request's
`Cookie` header. The API-set cookie domain is also `127.0.0.1`, so the normal
repro path does not depend on a remote server. The optional `Force Flush (SPI)`
switch intentionally exercises private WebKit SPI for diagnosis only.

If the kill script reports that no NetworkProcess exists, make sure the app has
loaded a WKWebView page once. On current simulator runtimes the script targets
host-side CoreSimulator `com.apple.WebKit.Networking` extension processes. You
can retry with `--host-pkill`, but that fallback is less targeted because it
kills host processes by executable name.
