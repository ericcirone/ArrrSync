![ArrrSync app icon](ArrrSync/Assets.xcassets/AppIcon.appiconset/ship-128.png)

# ArrrSync

**Ship your files.** ArrrSync publishes the contents of a local folder to an existing server directory over SSH. Preview changes, approve a manual upload, or enable automatic uploads for a validated job. The main window, menu bar, Settings and Captain’s Log share one serial queue.

## Build and run

Use Xcode 16 or newer with Swift 6 and the macOS SDK. The deployment target is macOS 15. Open `ArrrSync.xcodeproj`, select the **ArrrSync** scheme and run, or use the project’s Codex Run action.

```sh
./script/build_and_run.sh --verify
```

The script builds the Debug app at `.build/Build/Products/Debug/ArrrSync.app`. To build a local Release bundle, run:

```sh
xcodebuild -project ArrrSync.xcodeproj -scheme ArrrSync -configuration Release -derivedDataPath .build build
```

Use a current upstream rsync 3.x with protected arguments, itemized output and progress2 on both endpoints. ArrrSync checks an explicit executable or the Homebrew Apple Silicon, Homebrew Intel and system locations. On a Mac with Homebrew, `brew install rsync` installs it. The remote noninteractive SSH command path must also resolve a compatible `rsync`. GNU/Linux and macOS server probes use POSIX shell utilities, physical paths and platform-specific `stat`. IPv6 literals are outside the supported input syntax. An SSH alias can resolve to an IPv6 host.

## First upload

1. Select **New Job**, enter a name and choose a local directory.
2. Enter an SSH alias or hostname, optional username/port and an existing physical server path such as `/srv/website`. Top-level directories, the account home itself, symlink aliases and changed directory identities are blocked.
3. Select the agent, then **Test Connection** and **Save**. An unverified job can be saved as a draft. Choose separate destinations for different jobs.
4. Choose **Preview Changes** or **Upload Now…**. Review the destination, planned changes, skipped entries and logical file sizes. **Upload** performs a fresh dry run. A changed plan needs a new approval.
5. Enable **On local changes** or **Every N minutes** in the editor after validating the job. Close the main window to keep watching from the menu bar. Quit to stop all activity.

Copy can overwrite independent server edits. Server-only files survive, including when their local counterparts are removed. The engine skips symlinks and special files, preserves modification times, and leaves permissions, compression and checksum comparison optional. Exclusions are literal rsync pattern arguments in the order entered. For example, `.git/` excludes Git directories. Keep a separate backup of data you need to recover.

## SSH and 1Password

The default uses system OpenSSH and your SSH config. In 1Password, enable its SSH agent in **Settings → Developer** and make the desired SSH key available to the agent. Select **1Password** in the job or use **SSH configuration** with your existing IdentityAgent setting. The explicit option selects the standard group-container socket from Finder as well as Terminal. **Custom socket** accepts an absolute path or a home-relative path. Authorization and unlocking take place in the agent. [1Password SSH agent setup](https://developer.1password.com/docs/ssh/agent/)

- **Unknown host** — Verify the host key fingerprint with the server operator over a trusted channel. Connect once in Terminal using the same alias, username and port to enroll the verified key. Investigate any changed key with the operator.
- **Authentication failed** — Check the selected agent, unlock it, and approve the request. If a server limits offered keys, select the correct public identity in your SSH config. Interactive password fallback is disabled.
- **Directory changed or unavailable** — Verify the mount, directory owner, physical path and permissions. Reselect a replaced local directory and explicitly test and save the reviewed destination. Read, traversal and write checks during validation cannot predict disk-full errors or per-file ACLs.
- **Partial, canceled or interrupted** — Inspect Activity, correct the cause and preview again. Completed files can remain on the server. A transfer cancellation terminates the app-owned process group.
- **Corrupt library** — Quit the app and preserve the damaged file. Inspect the previous snapshot in `~/Library/Application Support/ArrrSync/library.previous.json`. Restore a verified copy as `library.json` after setting `paused` to true. Review jobs before resuming.

## Operation and distribution

Jobs, preferences and bounded activity history are written atomically under Application Support. The default history retention is 30 days, with at most 3,000 short diagnostic summaries. Settings can clear history. Diagnostics retain exit status and classified errors. Raw server banners, command environments and agent secrets are discarded.

File events trigger full scans after five quiet seconds or at most 60 seconds of continuous events. Watch mode reconciles on enable, launch, wake and volume changes. Intervals use upload completion time, with overdue work coalesced. Transient failures use 30-second, two-minute and five-minute retries. Pausing removes queued automatic work and allows the active operation to finish.

Use a trusted destination controlled by the SSH account. Inspection, dry run and upload are separate processes. Concurrent server mutations can race with these checks. Mirror deletion is deferred under the acceptance gate.

The project uses the configurable `ARRRSYNC_BUNDLE_ID` build setting (development default `local.ArrrSync`). For distribution, archive with your identifier, Developer ID signing identity, hardened runtime and notarization. App Sandbox is off for direct filesystem and SSH-agent access. The development build uses local signing. rsync is supplied by the user. The original icon includes the requested tattered sails and Jolly Roger.

See [verification results and release checks](TEST_REPORT.md) and the original [acceptance plan](ACCEPTANCE.md).
