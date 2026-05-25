# Test Results

## Build

```sh
Tools/Scripts/build-webkit --release --ios-simulator
```

Result: succeeded after the final source changes.

## Focused WebKit API Tests

All new tests in the patch were run once:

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

Result after the final source changes: `Ran 16 tests of 16 with 16 successful`.

The same focused set was also run for 10 iterations before the final pruning
adjustment:

```sh
Tools/Scripts/run-api-tests --release --ios-simulator --no-build --child-processes=1 --iterations=10 \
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

Result: all 16 focused tests passed for 10 iterations. After the final pruning
adjustment, the focused set was rerun once and passed, and the same tests also
passed again inside the full `WKHTTPCookieStore` suite.

## Related API Test Surfaces

```sh
Tools/Scripts/run-api-tests --release --ios-simulator --no-build --child-processes=1 WKHTTPCookieStore
```

Result: `Ran 37 tests of 37 with 37 successful`.

```sh
Tools/Scripts/run-api-tests --release --ios-simulator --no-build --child-processes=1 WKWebsiteDataStore
```

Result: `Ran 28 tests of 28 with 28 successful`.

An intermediate full `WKHTTPCookieStore` attempt had a one-off timeout in the
pre-existing `WKHTTPCookieStore.WebSocketCookiesFromRedirect` test. That test
passed immediately when rerun alone, and the full `WKHTTPCookieStore` suite then
passed 37/37 on a clean rerun.

## Style And Diff Hygiene

```sh
git diff --check -- Source/WebKit/NetworkProcess/Cookies/WebCookieManager.cpp Source/WebKit/NetworkProcess/Cookies/WebCookieManager.h Source/WebKit/NetworkProcess/NetworkProcess.cpp Source/WebKit/NetworkProcess/NetworkSessionCreationParameters.h Source/WebKit/NetworkProcess/NetworkSessionCreationParameters.serialization.in Source/WebKit/UIProcess/API/APIHTTPCookieStore.cpp Source/WebKit/UIProcess/API/APIHTTPCookieStore.h Source/WebKit/UIProcess/Network/NetworkProcessProxy.cpp Source/WebKit/UIProcess/WebsiteData/WebsiteDataStore.cpp Source/WebKit/UIProcess/WebsiteData/WebsiteDataStore.h Tools/TestWebKitAPI/Tests/WebKit/WKWebView/WKHTTPCookieStore.mm
```

Result: no whitespace errors.

```sh
Tools/Scripts/check-webkit-style --diff-files Source/WebKit/NetworkProcess/Cookies/WebCookieManager.cpp Source/WebKit/NetworkProcess/Cookies/WebCookieManager.h Source/WebKit/NetworkProcess/NetworkProcess.cpp Source/WebKit/NetworkProcess/NetworkSessionCreationParameters.h Source/WebKit/NetworkProcess/NetworkSessionCreationParameters.serialization.in Source/WebKit/UIProcess/API/APIHTTPCookieStore.cpp Source/WebKit/UIProcess/API/APIHTTPCookieStore.h Source/WebKit/UIProcess/Network/NetworkProcessProxy.cpp Source/WebKit/UIProcess/WebsiteData/WebsiteDataStore.cpp Source/WebKit/UIProcess/WebsiteData/WebsiteDataStore.h Tools/TestWebKitAPI/Tests/WebKit/WKWebView/WKHTTPCookieStore.mm
```

Result: `Total errors found: 0 in 11 files`.

## Public API iOS Repro App Against Patched Local WebKit

The app and the simulator NetworkProcess were verified to load frameworks from
`WebKitBuild/Release-iphonesimulator`.

Local framework UUIDs:

- WebKit: `126822D3-7C7F-34F7-B34A-95FED8AEE632`
- WebCore: `014E8780-A5D5-3237-BB3A-E46F671B8AAA`
- JavaScriptCore: `356AB3D9-55D2-3F03-8555-48960A47EDE1`

Validated scenarios:

- Default persistent store, API-set cookie, top-level reload after NetworkProcess kill: pass.
- Nonpersistent store, API-set cookie, top-level reload after NetworkProcess kill: pass.
- Default persistent store, API-set cookie, auto-fetch after foreground reload: pass.
- Nonpersistent store, API-set cookie, auto-fetch after foreground reload: pass.

After the UI label and CLI argument were updated to use `No Expires`, the public
API repro app was rebuilt successfully:

```sh
xcodebuild -project ManualTests/ios/PublicAPICookieLossRepro/PublicAPICookieLossRepro.xcodeproj -scheme PublicAPICookieLossRepro -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath ManualTests/ios/PublicAPICookieLossRepro/Build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

Result: `** BUILD SUCCEEDED **`.

Screenshots are in `../bug-report/screenshots/`.
