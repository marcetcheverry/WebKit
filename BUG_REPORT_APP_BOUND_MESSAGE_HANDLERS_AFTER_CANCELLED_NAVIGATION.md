# WKAppBoundDomains: a cancelled app-bound navigation removes message handlers after a non-app-bound iframe

## Summary

With `WKWebViewConfiguration.limitsNavigationsToAppBoundDomains` enabled, a
non-app-bound iframe can cause a later, cancelled navigation of the app-bound
main frame to lose `window.webkit.messageHandlers`.

The main document remains on its app-bound URL; the cancelled navigation does
not commit.

## Expected result

Cancelling a navigation in `WKNavigationDelegate` must leave the current
main-frame app-bound state, and therefore its message handlers, unchanged.

## Actual result

After the cancellation, `window.webkit.messageHandlers` is `null` in the
still-loaded app-bound main frame. WebKit emits:

```
WebKitNamespace::Ignoring messageHandlers() request for non app-bound domain
```

## Minimal reproduction

1. Set `limitsNavigationsToAppBoundDomains = YES`.
2. Load an app-bound main document containing a non-app-bound iframe.
3. From the main document, start a navigation to another app-bound URL.
4. In `decidePolicyForNavigationAction`, return `WKNavigationActionPolicyCancel`
   for that main-frame navigation.
5. Read `window.webkit.messageHandlers` in the unchanged main document.

It is `null` before this fix and remains available with the patch below.

The API regression test is:

```
InAppBrowserPrivacy.CancelingAppBoundNavigationAfterNonAppBoundSubframePreservesMessageHandlers
```

## Cause

`WebPageProxy::receivedNavigationActionPolicyDecision` deliberately skips
`setIsNavigatingToAppBoundDomainAndCheckIfPermitted` when the policy action is
`Ignore`. That preserves its existing page-level state, which may be `No`
after the non-app-bound iframe.

However, `WebFrame::didReceivePolicyDecision` unconditionally writes that
page-level state to the target frame. Thus an ignored navigation applies the
stale `No` to the app-bound main frame even though no navigation committed.

## Proposed fix

In `WebFrame::didReceivePolicyDecision`, only update the frame's app-bound
state for a policy decision that is not `PolicyAction::Ignore`.

This preserves the current document's state on cancellation and matches the
UI-process behavior, which does not update the page-level state for ignored
navigations.
