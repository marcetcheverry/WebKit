# Patch Submission Bundle

This folder contains the local patch and the text needed to prepare a WebKit
pull request. It does not submit anything.

## Files

- `WKWebsiteDataStore-api-cookie-network-process-restart.patch`: generated from
  the current worktree for the WebKit source/test files only.
- `COMMIT_MESSAGE_TEMPLATE.txt`: WebKit-style commit message body with a
  placeholder for the Bugzilla URL.
- `FIX_EXPLANATION.md`: technical explanation for reviewers.
- `TEST_RESULTS.md`: validation already run.
- `SUBMISSION_CHECKLIST.md`: steps to upload through WebKit's current process.
- `files-changed.txt` and `patch-stat.txt`: generated summary files.

## WebKit Submission Flow

Current WebKit guidance is to file or choose a Bugzilla bug, run style/tests,
commit locally, then upload a GitHub pull request with:

```sh
Tools/Scripts/git-webkit setup
git commit
Tools/Scripts/git-webkit pull-request
```

This folder is useful for review preparation, but the actual WebKit submission
should be made from the real worktree/commit rather than by uploading this
folder directly.

