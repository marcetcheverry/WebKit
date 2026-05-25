# Public API Cookie Loss Repro

This is a standalone iOS simulator app that uses public APIs only:

- `WKWebView`
- `WKWebsiteDataStore.default()` and `.nonPersistent()`
- `WKHTTPCookieStore.setCookie(_:)` / `delete(_:)`
- `HTTPCookie`
- `Network.framework` for an in-app loopback HTTP server

The app is intended to reproduce a shipping-WebKit behavior where a cookie set
through `WKHTTPCookieStore` can be absent from a later top-level HTTP request
after the WebKit NetworkProcess is killed while the app is backgrounded.

## Run

Boot a simulator, then:

```sh
cd ManualTests/ios/PublicAPICookieLossRepro
Scripts/build-install-run.sh booted
```

In the app:

1. Select `Default` or `Nonpersistent`.
2. Select `No Expires` or `Max-Age`.
3. Tap `Recreate` after changing the data-store mode.
4. Tap `Set + Load` to repeat the probe. The app also runs `Set + Load`
   automatically once at launch when the local server is ready.
5. Confirm the status says the top-level request included
   `at=AccessTokenValue`.
6. Background the app.
7. From the Mac, run:

```sh
ManualTests/ios/PublicAPICookieLossRepro/Scripts/kill-sim-network-process.sh booted
```

8. Bring the app back to the foreground. With `Auto reload on foreground`
   enabled, it reloads automatically; otherwise tap `Reload`.
9. Check the app log/status. A missing `at=AccessTokenValue` on the `/probe`
   top-level request is the bug signal.

The app also has a `Fetch` button to issue a same-origin `fetch('/fetch')` probe
from the loaded page.

When launching through `Tools/Scripts/run-webkit-app`, the app also accepts
`--persistent`, `--nonpersistent`, `--no-expires`, `--max-age`, and `--auto-fetch`
arguments so a specific mode can be selected before the automatic launch probe
runs. `--auto-fetch` runs the same-origin fetch probe after each completed
top-level navigation, including the foreground reload.

## Notes

The server binds to `127.0.0.1` inside the simulator and logs every request's
`Cookie` header. The cookie domain is also `127.0.0.1`, so the repro avoids
private WebKit SPI and does not depend on a remote server.

If the kill script reports that no NetworkProcess exists, make sure the app has
loaded a WKWebView page once. On current simulator runtimes the script targets
host-side CoreSimulator `com.apple.WebKit.Networking` extension processes. You
can retry with `--host-pkill`, but that fallback is less targeted because it kills
host processes by executable name.
