# ArrrSync implementation and verification

Tested November 30, 2026 on an arm64 Mac running macOS 27.2.1, Xcode 27.2, Homebrew rsync 3.4.1 (protocol 32) and system OpenSSH 10.5p1. All transfer targets were disposable directories. The SSH server bound only to loopback, with ephemeral host and client keys and private known_hosts files.

## Reproduce

```sh
ARRRSYNC_LARGE_FIXTURE=1 ./script/test.sh
./script/test_loopback.py
./script/build_and_run.sh --verify
```

The first command builds the application and XCTest bundle and invokes the XCTest runner directly. The host's initial Xcode-managed test session stalled during test-runner startup. The direct runner produced the results below. The loopback harness needs Python 3, upstream rsync, system OpenSSH client/server tools, and permission to bind a localhost port. It starts its own unprivileged sshd and ssh-agent and cleans up the fixture.

## Observed results

- **12 XCTest cases discovered, 11 passed in the large-fixture run.** The one fixture-dependent SSH case was then run separately and passed twice, once with a temporary identity file and once with a disposable SSH agent. The agent-only run removed the private key file before testing and used a socket path containing a space.
- **100,000 regular files** across 100 subdirectories produced 100,101 preview rows including directory metadata in **2.01 seconds**. This measured engine preview time with a local rsync transport and an empty destination. File creation and teardown were outside the measurement. The app displays 150 preview rows per page. GUI frame times and a 100k-entry populated remote destination remain unmeasured.
- **10 GiB sparse regular file** produced the expected logical preview size. A real rsync transfer reported byte progress and was canceled before publishing the final file. A separate cancellation test checked that a shell with a sleeping child released its pipes and finished within four seconds.
- **FSEvents and queue** initial watch reconciliation ran once. A 25-file burst produced one follow-up after the quiet period. Repeated requests while active coalesced to one queued operation, global pause removed pending automatic work, and a manual preview remained available while paused.
- **Build and launch** compiled the native app and embedded its icon. The launch script opened the bundle and confirmed its process. Interactive inspection of the window via Computer Use was unavailable because app access was not approved.

## Implementation log and acceptance coverage

| Slice and requirement IDs | Implementation | Evidence |
|---|---|---|
| 1 · J-01–08, H-03 | Job, FolderID, Store, JobEditor, engine discovery. Native folder selection, drafts, atomically replaced library, previous valid snapshot. | StoreTests round-trip and corruption preservation. CoordinatorTests recovery. Interactive editor CRUD still needs a visual pass. |
| 2 · S-01–07, AT-02–06 | Connection and ProcessRunner. Strict system SSH, explicit socket override, local and remote feature probes, physical path and device/inode checks. | ConnectionTests and real private sshd. Unknown and changed keys both failed with trust files byte-identical. 1Password-specific prompts remain manual. |
| 3 · T-01–10, AT-07–16 | Transfer uses individual arguments, protected remote operands, NUL-framed remote type inventory, itemized dry run and fresh-plan approval. Live progress and private process-group cancellation. | TransferTests, EngineIntegrationTests and CoordinatorTests. New and empty directories, overwrite, unchanged, excludes, server-only retention, skipped links, destination type conflicts, quoted/Unicode/control-character child names, stale plans, replaced server directory and cancellation. |
| 4 · H-01–05, AT-14/21/24 | MainWindow, PreviewSheet, Activity and Coordinator. Classified errors, exit codes, bounded history, private diagnostics and interrupted-run recovery. | Tested partial-status classification, cancellation history and crash recovery. Full hardware, disk-full, network interruption and retention matrix remains manual. |
| 5 · A-01–11, AT-17–20 | Scheduler and Coordinator. Recursive FSEvents, bounded debounce, serial queue, completion-based intervals, retry delays, wake/volume reconciliation, menu bar, SMAppService and opt-in notifications. | CoordinatorTests exercise coalescing, real local events, pause, manual availability and recovery. Sleep/login/provider authorization need real sessions. |
| 6 · T-11, M-01–07 | Copy-only MVP. Mirror controls and deletion arguments are absent. | Copy argument tests and server-only survival. Mirror gates are deferred. |
| 7 · B-01–05, AT-22/23/25 | Native adaptive UI, About/onboarding, status symbols and text, original icon catalog, packaging and setup instructions. | Built asset catalog and local launch. New Jolly Roger artwork covers 16–1024 pixel representations. Accessibility and appearance review remains open. |

## Remaining release checks

Use isolated test accounts and disposable folders for each check. Keep Mirror disabled.

1. Open the app from Finder on macOS 15 and a current Mac. Test the real 1Password provider with a locked vault, approval, denial and missing socket. Confirm the job requires attention on failure. Check custom username, port and a ProxyJump configuration as applicable.
2. On a disposable GNU/Linux server, test inaccessible directories, a replaced source volume, remote symlink substitution, space exhaustion, interrupted networking and permission failures. Confirm results and exit status in Activity, then re-preview after recovery. The live SSH runs above used a macOS server.
3. Create, rename, duplicate and delete drafts in the GUI. Relaunch and inspect persisted selections and configuration. Test filtering, keyboard focus, VoiceOver labels and light/dark presentation at minimum window size.
4. On an installed, signed copy, enable login launch and notifications. Close the main window, change a watched source, sleep/wake, pause and resume, and quit during an upload. Check the menu bar, one reconciliation after wake, notification deduplication and bounded retry timings.
5. Profile a populated remote tree over a representative network and perform a full large-file upload. The measured cancellation test covered a partial transfer. Complete Developer ID signing, notarization, Gatekeeper and distribution checks before public release.
