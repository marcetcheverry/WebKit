# Bug Report Bundle

Use this folder to file a WebKit Bugzilla report for API-set cookies missing
after a WebKit NetworkProcess restart.

## What To Attach

Attach this whole `bug-report` folder, or attach these pieces individually:

- `BUGZILLA_TEMPLATE.md`: paste-ready Bugzilla fields and description.
- `repro-app/PublicAPICookieLossRepro/`: standalone public API iOS simulator repro app.
- `screenshots/01-stock-default-api-cookie-before-networkprocess-kill.png`
- `screenshots/02-stock-default-api-cookie-after-networkprocess-kill-cookie-missing.png`
- `screenshots/03-patched-default-api-cookie-after-networkprocess-kill-reload-pass.png`
- `screenshots/04-patched-nonpersistent-api-cookie-after-networkprocess-kill-reload-pass.png`
- `screenshots/05-patched-default-api-cookie-after-networkprocess-kill-fetch-pass.png`
- `screenshots/06-patched-nonpersistent-api-cookie-after-networkprocess-kill-fetch-pass.png`
- `evidence/*.txt`: NetworkProcess kill command outputs from the successful patched runs.

## Issue Summary

Cookies set through `WKWebsiteDataStore.httpCookieStore.setCookie(_:)` can be
missing from later WKWebView HTTP requests after the app is backgrounded and the
WebKit NetworkProcess is terminated. The app returns to the foreground, the
web view reloads, the NetworkProcess is recreated, and the first request is sent
without the API-set cookie.

This is not a server-set cookie case. The repro app creates an `HTTPCookie` and
sets it through `WKHTTPCookieStore`. The bug is about API-set cookie state in
the recreated NetworkProcess, not a specific cookie lifetime. The repro app can
run both a `Max-Age` cookie and a cookie with no `Max-Age` or `Expires`
attribute.

The same bug class applies to:

- `WKWebsiteDataStore.default()` persistent stores.
- `WKWebsiteDataStore.nonPersistent()` stores.
- API-set cookies with `Max-Age` / `Expires`.
- API-set cookies with no `Max-Age` / `Expires`.
- Top-level document loads.
- Same-origin `fetch()` requests from the loaded page.

App-bound domains are not part of the repro because they do not change the
behavior.

## Repro App

The repro app is copied into:

```sh
repro-app/PublicAPICookieLossRepro
```

It uses public APIs only:

- `WKWebView`
- `WKWebsiteDataStore.default()` and `.nonPersistent()`
- `WKHTTPCookieStore.setCookie(_:)`
- `HTTPCookie`
- `Network.framework` for an in-app loopback HTTP server

The app intentionally uses `127.0.0.1` so the test case is self-contained and
does not depend on an external service. The server logs the raw `Cookie` header
received for each request. The real production failure was observed on non-
loopback domains; loopback here is only the reduced transport.
