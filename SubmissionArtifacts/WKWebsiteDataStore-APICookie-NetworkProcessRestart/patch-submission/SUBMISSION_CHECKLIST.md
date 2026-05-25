# Submission Checklist

1. File the Bugzilla bug using `../bug-report/BUGZILLA_TEMPLATE.md`.
2. Replace `BUG_NUMBER` in `COMMIT_MESSAGE_TEMPLATE.txt` with the new bug ID.
3. Run style checks:

   ```sh
   Tools/Scripts/check-webkit-style
   ```

4. Re-run the focused API tests:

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

5. Re-run the full changed-test set at least once:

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

6. Re-run the broader related API surfaces:

   ```sh
   Tools/Scripts/run-api-tests --release --ios-simulator --no-build --child-processes=1 WKHTTPCookieStore
   Tools/Scripts/run-api-tests --release --ios-simulator --no-build --child-processes=1 WKWebsiteDataStore
   ```

7. Optionally re-run the public API app scenarios in `../bug-report/repro-app`.
8. Configure upload support if needed:

   ```sh
   Tools/Scripts/git-webkit setup
   ```

9. Commit the WebKit source/test changes with the WebKit commit message.
10. Upload the pull request:

   ```sh
   Tools/Scripts/git-webkit pull-request
   ```

11. Add the Bugzilla URL to the GitHub PR if the tooling does not do that
   automatically.
