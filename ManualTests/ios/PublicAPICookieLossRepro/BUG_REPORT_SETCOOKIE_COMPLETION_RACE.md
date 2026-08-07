# Bugzilla draft: `WKHTTPCookieStore.setCookie` completion can fire when the cookie was not set after NetworkProcess IPC failure

## Suggested Bugzilla fields

- Product: `WebKit`
- Component: `WebKit API`
- Version: `WebKit Nightly Build` / `Other`
- Platform: `iOS`
- OS: `iOS Simulator` (also relevant to iOS apps using `WKWebView`)
- Severity: `Normal`
- Priority: leave as default
- Keywords: `HasReduction` if you can set it
- URL: leave empty; attach the reduced `TestWebKitAPI` patch instead

## Summary

`WKHTTPCookieStore.setCookie` completion can fire after NetworkProcess IPC failure even though the cookie was not set

## Description

`WKHTTPCookieStore.setCookie(_:completionHandler:)` can invoke its completion handler even when the `SetCookie` IPC to the WebKit `NetworkProcess` was canceled before `WebCookieManager::setCookie` handled the request. Because the public API completion has no error result, an app cannot distinguish this failed write from a successful cookie installation.

This matters for native apps that use `WKHTTPCookieStore` to bridge authentication/session state into `WKWebView`. The app can treat the completion as success, then immediately load a `WKWebView` that does not have the cookie.

## Version tested

Source inspection was verified against current `origin/main` at:

```text
7480b77ceddbea49a263c0f75126a61c06ef9cc6 [LBSE] Simplify SVG transform paint/hit-test recursion
```

The reduced local reproducer patch was prepared in this checkout on branch `bug-reporting`, based on:

```text
ca57144f57835ba7f0b30be568ee7602215dba40 Add cookie persistence bug reporting artifacts
```

## Expected behavior

If `WKHTTPCookieStore.setCookie` completes successfully, the requested cookie should have been installed in the target `WKWebsiteDataStore`'s cookie store.

If WebKit cannot install the cookie because the `NetworkProcess` IPC was canceled, the public API should either:

1. retry/recover internally before invoking the existing completion handler; or
2. surface an error through an API that can distinguish failure from success.

At minimum, the existing completion should not be indistinguishable from a successful write when the cookie mutation was never handled.

## Actual behavior

The completion handler can fire even though the cookie was not set.

The reduced repro forces the next `NetworkProcess` launch to fail, calls `WKHTTPCookieStore.setCookie`, observes that the completion handler fires, then verifies with `getAllCookies` that the requested cookie is absent.

This deterministically exercises the same async-reply cancellation behavior that can also happen if the `NetworkProcess` dies after an async reply handler is registered but before the `SetCookie` message is processed.

## Steps to reproduce with reduced `TestWebKitAPI` test

A reduced test has been added locally to:

```text
Tools/TestWebKitAPI/Tests/WebKit/WKWebView/WKHTTPCookieStore.mm
```

Test name:

```text
TestWebKitAPI.WKHTTPCookieStore.DefaultStoreAPICookieSetCompletionAfterNetworkProcessLaunchFailureDoesNotSetCookie
```

Run just this test:

```sh
Tools/Scripts/run-api-tests \
  --ios-simulator \
  --release \
  --no-build \
  TestWebKitAPI.WKHTTPCookieStore.DefaultStoreAPICookieSetCompletionAfterNetworkProcessLaunchFailureDoesNotSetCookie
```

The local test is currently written as a reproducer of existing behavior: it asserts that the completion fires and the cookie is missing. For a future regression test after a fix, the final assertion should be inverted so that successful completion requires the cookie to be visible, or updated to assert an explicit error if WebKit adds an error-returning API.

If `TestWebKitAPI` has not already been built locally, omit `--no-build` from the command.

## Reduced test behavior

The test does this:

1. Uses `WKWebsiteDataStore.defaultDataStore`.
2. Clears cookies.
3. Kills any existing `NetworkProcess` for the data store.
4. Calls `+[WKWebsiteDataStore _makeNextNetworkProcessLaunchFailForTesting]`.
5. Calls `dataStore.httpCookieStore setCookie:completionHandler:`.
6. Waits for the completion handler.
7. Calls `getAllCookies`.
8. Verifies the cookie is not present.

Relevant local helper/test functions:

```text
killNetworkProcessIfExistsAndWaitForExit(...)
getAllCookiesDoesNotContainAccessTokenCookieAndWait(...)
DefaultStoreAPICookieSetCompletionAfterNetworkProcessLaunchFailureDoesNotSetCookie
```

## Technical notes

The public API has a void completion:

```objc
- (void)setCookie:(NSHTTPCookie *)cookie completionHandler:(void (^)(void))completionHandler;
```

The WebKit IPC message also has an empty reply payload:

```text
void SetCookie(PAL::SessionID sessionID, Vector<WebCore::Cookie> cookie, uint64_t cookiesVersion) -> ()
```

The UI process sends the cookie mutation through `WebsiteDataStore::setCookies`:

```cpp
void WebsiteDataStore::setCookies(Vector<WebCore::Cookie>&& cookies, CompletionHandler<void()>&& completionHandler)
{
    protect(networkProcess())->sendWithAsyncReply(Messages::WebCookieManager::SetCookie(m_sessionID, WTF::move(cookies), ++m_cookiesVersion), WTF::move(completionHandler));
}
```

The `NetworkProcess` handler completes even in the defensive missing-storage-session case:

```cpp
void WebCookieManager::setCookie(PAL::SessionID sessionID, const Vector<Cookie>& cookies, uint64_t cookiesVersion, CompletionHandler<void()>&& completionHandler)
{
    if (CheckedPtr storageSession = m_process->storageSession(sessionID)) {
        for (auto& cookie : cookies)
            storageSession->setCookie(cookie);
        storageSession->setCookiesVersion(cookiesVersion);
    } else
        RELEASE_LOG_ERROR(Storage, "%p - WebCookieManager::setCookie failed to set cookies and version (%" PRIu64 ") for session %" PRIu64, this, cookiesVersion, sessionID.toUInt64());
    completionHandler();
}
```

If the IPC send fails or the connection is invalidated, WebKit cancels the async reply by invoking the reply handler with a null connection/decoder. For an empty reply, cancellation eventually calls the original completion with no arguments, which is indistinguishable from success.

Relevant source paths:

```text
Source/WebKit/UIProcess/API/Cocoa/WKHTTPCookieStore.mm
Source/WebKit/UIProcess/API/APIHTTPCookieStore.cpp
Source/WebKit/UIProcess/WebsiteData/WebsiteDataStore.cpp
Source/WebKit/NetworkProcess/Cookies/WebCookieManager.messages.in
Source/WebKit/NetworkProcess/Cookies/WebCookieManager.cpp
Source/WebKit/Platform/IPC/Connection.h
Source/WebKit/Platform/IPC/Connection.cpp
```

## Why this should be tracked separately from cookie persistence/durability bugs

This bug is about `WKHTTPCookieStore` completion semantics when the cookie IPC is canceled before the mutation is handled.

A separate related issue is persistent-cookie durability after a cookie was accepted by the `NetworkProcess` but lost because the process died before CFNetwork persisted the cookie to disk. That durability issue is different: in that case `WebCookieManager::setCookie` may have handled the mutation, but the replacement `NetworkProcess` later reloads stale persistent storage.

This report is narrower: the public API can report completion even when WebKit did not install the cookie at all.

## Related Bugzilla search results

I did not find an obvious duplicate for this exact failure mode.

Potentially related, but different, reports:

- [Bug 185483](https://bugs.webkit.org/show_bug.cgi?id=185483): the cookie is not set and completion is not called until another action initializes the website data store. This report differs because completion is called even though the cookie mutation was not handled.
- [Bug 213636](https://bugs.webkit.org/show_bug.cgi?id=213636): persistent default-store cookies should flush to disk before `setCookie` completion. This report differs because it is about IPC cancellation before the `NetworkProcess` handles the mutation, not durability after a handled mutation.

## Possible fixes

1. Retry internally if the async reply is canceled before `SetCookie` is acknowledged.
   - Preserve the existing void public completion, but only call it after retry succeeds or WebKit has otherwise recovered.
2. Add an error-returning API variant for cookie mutations.
   - For example, `setCookie:completionHandlerWithError:` or a Swift async throwing variant.
   - Existing void completion could remain compatibility behavior.
3. Change the internal IPC reply contract so `SetCookie` acknowledges whether the mutation was actually handled.
   - This would not by itself solve public API compatibility, but it would let WebKit distinguish handled mutations from canceled IPC.
4. Keep pending API cookie mutations in UIProcess recovery metadata until the `NetworkProcess` acknowledges them.
   - On `NetworkProcess` replacement, replay pending mutations before considering API-set cookies installed.

## Attachments to include

- Reduced `TestWebKitAPI` patch containing `DefaultStoreAPICookieSetCompletionAfterNetworkProcessLaunchFailureDoesNotSetCookie`.
- Optional: any console output from running the single API test.
