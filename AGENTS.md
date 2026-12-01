# ArrrSync — notes for coding agents

ArrrSync is a native macOS app (Swift 6, SwiftUI, macOS 15+) that uploads a local folder to a server directory with rsync over SSH. It previews every change first and never deletes anything on the server (copy mode only). It is local-first: no accounts, backend or telemetry.

## Specs

Read the spec that covers your change before editing. Where they conflict with convenience, the specs win.

- [ENGINE.md](ENGINE.md) — architecture, SSH and rsync contract, and the **mandatory execution-safety rules**. Read it before touching anything in `Core/`.
- [REQUIREMENTS.md](REQUIREMENTS.md), [UI.md](UI.md), [ACCEPTANCE.md](ACCEPTANCE.md), [BRAND.md](BRAND.md) — product behavior, UI, test plan, tone.
- [README.md](README.md) — user-facing docs. Update it when behavior or settings change.
- BUILD_PROMPT.md and TEST_REPORT.md record the original MVP build. They are history, not current instructions.

## Layout

- `ArrrSync/Core/` — no UI. `Models.swift` (Job, Library, Problem, FolderID), `Connection.swift` (ssh options, connection test, host-key scan and trust), `Transfer.swift` (preview/upload, rsync output parsing), `ProcessRunner.swift` (posix_spawn, process groups, cancellation, error classification), `JobLog.swift` (live log), `Store.swift` (atomic JSON persistence).
- `ArrrSync/Services/` — `Coordinator.swift` (the single `@MainActor` model and the serial job queue), `Scheduler.swift` (FSEvents and interval automation), `HelpContent.swift` (the in-app help topics, kept free of SwiftUI so tests can check them).
- `ArrrSync/App/` — SwiftUI views and windows, the menu bar extra and the app delegate. `Help.swift` renders the Help window; update `HelpContent.swift` when behavior, labels or messages change.
- `ArrrSyncTests/` — XCTest. `EngineIntegrationTests` runs real rsync through a local pipe transport, or through a disposable sshd when run by `script/test_loopback.py`.
- The Xcode project uses synchronized folders: new `.swift` files under `ArrrSync/` or `ArrrSyncTests/` join their target automatically.
- `ArrrSync-Info.plist` holds Info.plist keys that Xcode can't generate from `INFOPLIST_KEY_` settings (the default notification style, Alerts). It's merged into the generated Info.plist and stays outside `ArrrSync/` so the synchronized folder doesn't copy it as a resource.

## Build and test

Prerequisite: upstream rsync 3.x from Homebrew (`/opt/homebrew/bin/rsync`). macOS's `/usr/bin/rsync` is openrsync, which ArrrSync rejects.

```bash
./script/test.sh               # build for testing, then run the full XCTest bundle
python3 script/test_loopback.py   # rerun the engine tests against a disposable localhost sshd (run test.sh first)
./script/build_and_run.sh      # Debug build and launch
```

- Run both test scripts before finishing any change to `Core/` or `Services/`. Expect "2 tests skipped" from `test.sh`: those two run only under the loopback script or with `ARRRSYNC_LARGE_FIXTURE=1`.
- If your agent runs commands in a sandbox, `xcodebuild` and `xctest` usually need to run outside it, because they write to `.build/` and the temporary folder and spawn ssh. `git push`, `gh` and `notarytool` need network access.
- The Debug app's bundle ID is `local.ArrrSync`, and it reads the real job library in `~/Library/Application Support/ArrrSync/`. Check that library before launching the app on a machine with jobs, because enabled jobs can start uploading.
- Never point tests or manual checks at a real server. Use temporary folders, the pipe transport or the loopback sshd.

## Rules that are easy to break

- **Safety first.** Every upload is preceded by a fresh dry run. Server paths whose type changes (file, folder or symlink) block the upload. Destination identity (device and inode) is rechecked. Don't add `--delete` or any other destructive rsync flag, and don't add automatic retries of failing transfers.
- **rsync output is parsed strictly.** Itemized lines use `--out-format=ARR|%i|%l|%M|…|%n`. Any line that isn't one of these is an error that blocks the upload: an `ARR|` line, "skipping non-regular file", the two `--info=stats1` summary lines (`Transfer.isSummary`), or an upload progress record. If you add an rsync flag that prints something new, recognise those lines explicitly and add a test. Progress records only update the status text and must never stop a transfer.
- **ssh options:** ssh uses the first value it sees for each option, so overrides must come before `Connection.options(job)`. Keep `-oLogLevel=ERROR`: OpenSSH 10 prints post-quantum warnings on stderr. Keep `BatchMode`, `StrictHostKeyChecking=yes` and `UpdateHostKeys=no`. Run remote commands as `sh -s` with the script on stdin (`Connection.script`), so the server account's login shell (fish, zsh, …) doesn't matter.
- **Host keys** the user trusts in ArrrSync go to `~/Library/Application Support/ArrrSync/known_hosts`, which is passed as an extra `GlobalKnownHostsFile`. Never write to `~/.ssh` or change the user's SSH config.
- **Saved-data compatibility:** `Job` and `Library` use synthesized `Codable`. A new field must be optional, or old libraries fail to load. See `Job.symlinkMode` for the pattern. Settings needed at launch, before the library loads, go in `UserDefaults` (for example `menuBarOnly`).
- **Privacy:** don't persist command environments, agent sockets or key material. Error messages shown to users come from known patterns in `ProcessRunner.classify`, never raw server output. The live log is in memory only, and control characters are escaped.
- **macOS permissions:** apps can't grant themselves Full Disk Access. The UI offers `Recovery.privacySettings`, which opens the right System Settings pane.
- **UI text** is short and plain, with typographic quotes and apostrophes (’ “ ”), and follows BRAND.md. The nautical theme stays out of functional labels and warnings.

## Git and releases

- Commit, push, tag or release only when the user asks. Commit messages: an imperative subject of about 72 characters, a blank line, then a body explaining what changed, why, and how it was verified.
- Version numbers aren't stored in the project. They're passed at build time: `MARKETING_VERSION=X.Y.Z` and `CURRENT_PROJECT_VERSION=N`. The build number must go up with every release (0.1.9 was build 10).
- Release settings live in `.env` at the repo root, which git ignores (see `.env.example`): `ARRRSYNC_BUNDLE_ID` (the release bundle ID) and `NOTARYTOOL_PROFILE` (the notarytool keychain profile name). Read only those two keys. If `.env` or either key is missing, stop and ask the maintainer. Never guess a bundle ID or reuse one from a release, tag or another project: forks must ship under their own.
- Release steps, all from the exact commit being released (outputs go to `.build/release/X.Y.Z/`, which git ignores):
  1. Build a universal Release in a fresh derived-data folder, with signing turned off at build time, passing the bundle ID from `.env`:
     ```bash
     xcodebuild -project ArrrSync.xcodeproj -scheme ArrrSync -configuration Release -derivedDataPath .build/release/X.Y.Z/dd -destination generic/platform=macOS ONLY_ACTIVE_ARCH=NO ARCHS="arm64 x86_64" MARKETING_VERSION=X.Y.Z CURRENT_PROJECT_VERSION=N ARRRSYNC_BUNDLE_ID="$ARRRSYNC_BUNDLE_ID" CODE_SIGNING_ALLOWED=NO build
     ```
     Confirm the version with `plutil` and the architectures with `lipo -archs`.
  2. Sign with the maintainer's Developer ID Application identity (`security find-identity -v -p codesigning`): `codesign --force --options runtime --timestamp --sign "<identity>" ArrrSync.app`, then `codesign --verify --deep --strict`.
  3. Zip with `ditto -c -k --keepParent`, then run `xcrun notarytool submit <zip> --keychain-profile "$NOTARYTOOL_PROFILE" --wait`. Keep credentials out of commands and logs.
  4. Run `xcrun stapler staple` and `stapler validate`. `spctl --assess --type execute --verbose=2` must report `source=Notarized Developer ID`.
  5. Package `ArrrSync-X.Y.Z-macOS-universal.zip` (`ditto -c -k --keepParent`) and its `.sha256` (`shasum -a 256`), and check it with `shasum -c`.
  6. Create an annotated tag `vX.Y.Z` on the commit and push it. Then run `gh release create vX.Y.Z <zip> <zip>.sha256 --verify-tag --title "ArrrSync X.Y.Z"`. Write user-facing notes, ending with the standard install paragraph. Report the submission ID, the Gatekeeper result, the archive path and the checksum.
