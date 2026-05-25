# Bugzilla Template

## Suggested Fields

- Product: `WebKit`
- Component: `New Bugs`
- Platform: closest iOS/iPhone option available
- OS: closest iOS option available
- Severity: `Normal`
- Priority: leave default
- URL: leave blank; attach the repro app instead
- Keywords: add the iOS keyword if available in the Bugzilla UI

The WebKit bug report guidelines say to use `New Bugs` if there is doubt about
the exact component. This bug is in the WKWebsiteDataStore/WKHTTPCookieStore
NetworkProcess restart path, so a WebKit maintainer can move it to the precise
component if needed.

## Suggested Summary

```text
WKHTTPCookieStore API-set cookies are missing from WKWebView requests after NetworkProcess restart
```

## Suggested Description

```text
API-set cookies can be missing from WKWebView requests after the app is backgrounded and the WebKit NetworkProcess is terminated.

This is not a server-set cookie case. The repro app creates an HTTPCookie and sets it with:

    webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie)

The bug is not limited to server-set cookies or cookies that lack expiry metadata. It affects
cookies whose authoritative mutation came from the WKWebsiteDataStore/
WKHTTPCookieStore API, including cookies with Max-Age/Expires and cookies with
no Max-Age/Expires. The attached app can run both variants.

Observed behavior:

1. A WKWebView is configured with either WKWebsiteDataStore.default() or WKWebsiteDataStore.nonPersistent().
2. The app sets a cookie named "at" with value "AccessTokenValue" through WKHTTPCookieStore.
3. The app loads an HTTP page from the in-app loopback server.
4. The first top-level request includes:

       Cookie: at=AccessTokenValue

5. The app is backgrounded.
6. The WebKit NetworkProcess for the simulator is killed.
7. The app is foregrounded and the WKWebView reloads.
8. On affected WebKit builds, the next top-level request is sent without the cookie:

       Cookie: (none)

Expected behavior:

After NetworkProcess restart, the recreated NetworkProcess/session should receive the cookies that were set through the WKWebsiteDataStore/WKHTTPCookieStore API so that the top-level reload and same-origin fetch both include:

    Cookie: at=AccessTokenValue

Affected variants:

- WKWebsiteDataStore.default(), API-set cookie
- WKWebsiteDataStore.nonPersistent(), API-set cookie
- Cookies with Max-Age/Expires
- Cookies with no Max-Age/Expires
- Top-level HTTP navigation
- Same-origin fetch('/fetch') from the loaded page

App-bound domains are not involved; they make no difference to the failure.

The attached repro app uses 127.0.0.1 only to keep the test self-contained. The production failure was observed with non-loopback domains as well. The app logs the raw Cookie header seen by the server, so the bug signal is independent of page rendering.

Environment used for local repro and verification:

- Xcode 26.4.1, build 17E202
- iOS 26.4 simulator family
- WebKit checkout base revision: 8927dd95e82b71c4a0820358d5734bb7bf038ef3

Attachments:

- PublicAPICookieLossRepro: public API iOS simulator repro app
- screenshots/01-stock-default-api-cookie-before-networkprocess-kill.png
- screenshots/02-stock-default-api-cookie-after-networkprocess-kill-cookie-missing.png
- screenshots/03-patched-default-api-cookie-after-networkprocess-kill-reload-pass.png
- screenshots/04-patched-nonpersistent-api-cookie-after-networkprocess-kill-reload-pass.png
- screenshots/05-patched-default-api-cookie-after-networkprocess-kill-fetch-pass.png
- screenshots/06-patched-nonpersistent-api-cookie-after-networkprocess-kill-fetch-pass.png
```

## Repro Steps To Paste

```text
1. Boot an iOS simulator.
2. Build and launch the attached public API repro app:

       cd repro-app/PublicAPICookieLossRepro
       Scripts/build-install-run.sh booted

3. In the app, select Default or Nonpersistent, then select either No Expires or Max-Age.
4. If changing the data store, tap Recreate.
5. Tap Set + Load.
6. Confirm the app shows:

       last top-level Cookie: at=AccessTokenValue

7. Background the app.
8. Kill the WebKit NetworkProcess:

       Scripts/kill-sim-network-process.sh booted

   The script first tries:

       xcrun simctl spawn <udid> launchctl kill SIGKILL system/com.apple.WebKit.Networking
       xcrun simctl spawn <udid> launchctl kill SIGKILL system/com.apple.WebKit.Networking.Development

   On current simulator runtimes it may instead kill the host-side CoreSimulator ExtensionKit process whose command line contains com.apple.WebKit.Networking.

9. Foreground the app. With Auto reload on foreground enabled, the WKWebView reloads automatically.
10. On affected builds, observe:

       last top-level Cookie: (none)
       WAIT/FAIL: last top-level request did not include at=AccessTokenValue

11. For the fetch variant, launch through WebKit's run-webkit-app with --auto-fetch:

       Tools/Scripts/run-webkit-app --release --iphone-simulator <path-to-PublicAPICookieLossRepro.app> --persistent --max-age --auto-fetch
       Tools/Scripts/run-webkit-app --release --iphone-simulator <path-to-PublicAPICookieLossRepro.app> --nonpersistent --max-age --auto-fetch
       Tools/Scripts/run-webkit-app --release --iphone-simulator <path-to-PublicAPICookieLossRepro.app> --persistent --no-expires --auto-fetch
       Tools/Scripts/run-webkit-app --release --iphone-simulator <path-to-PublicAPICookieLossRepro.app> --nonpersistent --no-expires --auto-fetch

   Then repeat the background, kill, foreground sequence. The app records both:

       last top-level Cookie: ...
       last fetch Cookie: ...
```
