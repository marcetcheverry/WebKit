# WKWebsiteDataStore API Cookie NetworkProcess Restart Artifacts

This folder is split into two submission-oriented bundles:

- `bug-report/`: material to file a WebKit Bugzilla report.
- `patch-submission/`: material to submit the WebKit fix for review.

The WebKit worktree itself is unchanged except for the source/test patch and the
manual repro app already present in the repo. These artifact folders are copies
and generated submission notes.

## WebKit Process References

- Bug reports: https://webkit.org/reporting-bugs/
- Bug report content guidelines: https://webkit.org/bug-report-guidelines/
- Patch contribution flow: https://webkit.org/contributing-code/

The current WebKit process is: file or choose a Bugzilla bug, develop the fix
with regression tests, commit locally with WebKit's commit message template, and
upload a pull request with `Tools/Scripts/git-webkit pull-request`.

## Current Local Evidence

- Base checkout revision: `8927dd95e82b71c4a0820358d5734bb7bf038ef3`
- Xcode: `26.4.1`, build `17E202`
- Simulator runtime used: iOS 26.4 family
- Patched local WebKit framework UUIDs:
  - WebKit: `126822D3-7C7F-34F7-B34A-95FED8AEE632`
  - WebCore: `014E8780-A5D5-3237-BB3A-E46F671B8AAA`
  - JavaScriptCore: `356AB3D9-55D2-3F03-8555-48960A47EDE1`

