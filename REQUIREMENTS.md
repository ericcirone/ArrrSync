# ArrrSync — product requirements — v1

## Objective and core workflow

A developer or power user has a local project, assets, or documents folder and wants to keep a corresponding server directory up to date. Configure once, then push changes manually or automatically. A successful run means rsync completed the requested push, not that the destination remains continuously identical to the source.

Primary flow: New Job → Choose Local Folder → Enter SSH Host and Remote Directory → Test Connection → Save → Preview → Upload → Optionally enable automatic uploads.

The app is a one-way publisher, not a backup system, atomic deployment system, or bidirectional sync service. No source files are deleted or modified by transfer operations. Existing remote files may be overwritten when the local version differs; independent remote edits are not protected by conflict detection. Make this explicit in onboarding and job settings.

Priority: Must = MVP; Should = add if straightforward after Must items; Later = excluded from v1. IDs are stable.

## Job configuration

| ID | Priority | Requirement |
|---|---|---|
| J-01 | Must | Create, edit, duplicate, rename, and delete saved jobs. Deleting a job removes only its configuration/history as explicitly confirmed, never user files. |
| J-02 | Must | Each job has a unique identifier, name, one local directory, and one remote SSH directory. Names need not be unique; disambiguate by path. |
| J-03 | Must | Choose local directory using a native folder picker; display path and availability. Persist access/identity as needed. |
| J-04 | Must | Select an existing SSH config alias or enter host, optional username and port. Enter an absolute remote directory; test that it already exists and is accessible. No automatic remote-root creation. |
| J-05 | Must | Persist jobs, settings, last result and schedule across launches; save atomically with a schema version. |
| J-06 | Must | Allow ordered, simple rsync exclude patterns, one per line; presets are optional and editable. No surprise hidden exclusions. |
| J-07 | Must | Expose copy mode (default), optional preserve permissions, compression, and optional checksum comparison. Default all three options off; preserve file modification times by default. |
| J-08 | Must | Save disabled/incomplete jobs without running them; prevent enabling invalid jobs until connection and path validation succeeds. |
| J-09 | Should | Import aliases from SSH config as a convenience (OpenSSH remains authoritative); typed alias always works without an importer. |
| J-10 | Should | Export/import job configuration without secrets; imported jobs are disabled and require validation. |

## SSH and engine

| ID | Priority | Requirement |
|---|---|---|
| S-01 | Must | Use system OpenSSH and its existing config, keys, known_hosts, and supported aliases; do not reimplement SSH. |
| S-02 | Must | Support standard agent and 1Password agent. Default to system/config behavior; offer explicit 1Password/custom socket selection and diagnose unavailable sockets. |
| S-03 | Must | Never request/store a 1Password master password, private key material or SSH password. Agent authorization is handled by the agent itself. |
| S-04 | Must | Test connectivity, verified host identity, remote rsync availability and destination directory access; provide readable result and remediation. |
| S-05 | Must | Reject unknown/changed host keys for background transfers; provide instructions to verify/enroll via Terminal. Never disable verification or blindly trust a scan. |
| S-06 | Must | Discover compatible local rsync (user path, common Homebrew locations, system path if compatible); show version and setup guidance when unavailable. |
| S-07 | Must | Check local and remote rsync capabilities; unsupported features fail clearly. No silent switch to scp or SFTP. |

## Manual transfer

| ID | Priority | Requirement |
|---|---|---|
| T-01 | Must | Push the contents of the selected local directory into the configured remote directory, not an extra wrapper folder. |
| T-02 | Must | Support new/changed regular files, nested folders, and empty directories; skip unchanged files according to rsync quick check by default. |
| T-03 | Must | Preview via read-only rsync dry run; show new, modified, metadata-only, skipped/unknown as appropriate, and deletion actions in mirror mode. |
| T-04 | Must | Preview shows destination host/path, counts, and logical file sizes or clearly labeled estimates when available; no fake byte estimates. |
| T-05 | Must | Manual Upload button produces a preview by default and offers confirmation. No-change previews report that nothing needs updating. |
| T-06 | Must | Show current operation phase, current file when available, bytes/percentage when reliable, elapsed time and outcome. Use indeterminate progress when totals are not known. |
| T-07 | Must | Cancel active or queued operations without claiming rollback; report partial transfer possibility and allow a subsequent retry. |
| T-08 | Must | Copy mode does not delete unrelated remote files or remove files from the local source; see ENGINE.md for type-conflict handling. |
| T-09 | Must | Support exclusions for both preview and actual upload consistently. Excluded destination paths are protected from mirror deletions. |
| T-10 | Must | Distinguish success, no changes, warning/partial, failure, cancellation and blocked/attention-required. Never label failed or incomplete jobs as synced. |
| T-11 | Should | Manual-only Mirror mode: remove extra remote entries after a fresh, approved deletion preview, with limits and fail-closed rules. Do not ship unless all mirror safety tests pass. |
| T-12 | Should | Simple optional remote folder browse, read-only; manual path entry is sufficient for MVP. Do not build a full remote file manager. |

## Automation

| ID | Priority | Requirement |
|---|---|---|
| A-01 | Must | Per job: Manual (default), On local changes, or Every N minutes (minimum 1 minute; default 15). Modes are mutually exclusive. |
| A-02 | Must | Local changes use FSEvents and a 5-second trailing debounce, capped at 60 seconds from the first dirty event. Schedule an initial reconciliation when enabling watch mode and after app launch/wake. |
| A-03 | Must | Run a full incremental rsync scan, not a hand-built event-only file list. Treat event loss/root changes as requiring reconciliation or reauthorization. |
| A-04 | Must | Allow only one active transfer/preview globally initially; coalesce repeated triggers for a job, retaining one follow-up run if changes arrive while active. Use a fair queue. |
| A-05 | Must | Background jobs always use Copy mode; never propagate deletions automatically in v1. |
| A-06 | Must | Global pause/resume and per-job enable/disable; pause blocks new automatic work, not an already running operation. Manual operations remain available. |
| A-07 | Must | If a transient network failure occurs, retry at 30s, 2m and 5m, then wait for manual action, a new event or the next interval; no tight loops. A network path change (another network, a VPN connecting) is such an event: after a 10-second settle, retry each job whose last automatic run failed with a network error, at most once a minute, restarting its backoff. Authentication/host-key/path/safety failures require attention, not repeated prompts. A locked or unapproved SSH agent holds the job's automation (job stays enabled and validated) until the user retries from an actionable notification or runs the job. |
| A-08 | Must | Continue running when the main window is closed; quitting or logging out stops all activity. No promise of operation during sleep. |
| A-09 | Must | Optional launch at login using SMAppService; show permission/status when login launch is disabled by macOS. |
| A-10 | Must | Menu bar icon reflects active/idle/attention/paused; list jobs and permit manual upload, status navigation and pause/resume. |
| A-11 | Must | Notify on failures (opt-in macOS notification permission); success notifications optional and off by default. Avoid repeated identical failure notifications. |

## Activity and settings

| ID | Priority | Requirement |
|---|---|---|
| H-01 | Must | Keep per-job and global activity history with run type, timestamps, result, duration, counters if known, and error detail. |
| H-02 | Must | Store bounded logs locally, redact secrets and control sequences, allow copying diagnostics; remote/local paths may be sensitive and stay on-device. |
| H-03 | Must | Default history retention 30 days and log storage cap 50 MB, configurable or documented; active run logs not pruned. |
| H-04 | Must | Global settings include rsync executable, SSH agent preference, how long automatic uploads wait for the server and SSH agent, launch at login, notifications, and history clearing. |
| H-05 | Must | No accounts, analytics, background network access other than configured SSH transfers, or cloud storage of configuration. |

## Branding requirements

| ID | Priority | Requirement |
|---|---|---|
| B-01 | Must | Use the exact display name ArrrSync (three Rs) and tagline “Ship your files.” in About and onboarding. |
| B-02 | Must | Maintain a professional native Mac interface; apply restrained nautical accents and original icon direction per BRAND.md. |
| B-03 | Must | Keep technical actions, transfer direction, error states and destructive confirmations explicit; thematic wording is secondary and never changes behavior. |
| B-04 | Must | Ensure theme colors remain accessible in light and dark mode; do not rely on color alone to convey status. |
| B-05 | Should | Provide an original sailing-ship/sync-arrow app icon and a monochrome menu bar template icon; document provisional assets if final art is not available. |

## Nonfunctional requirements

- Native Mac appearance, system light/dark mode, VoiceOver labels, keyboard navigation and native menus. Main thread never blocks on I/O.
- Support normal developer project sizes and large files; stream logs and preview rows, paginate large lists, avoid reading file contents into app memory. Design target: 100k entries and 10 GB individual file, not a measured claim.
- Reliability and visibility beat speed or adding features. A destination may change between preview and transfer; the UI must not imply transactional semantics.
- Store no credentials. Use SSH authentication configuration only. Use safe path handling and process isolation (see ENGINE.md).

## Explicitly out of scope

Two-way sync, download, native cloud APIs, local-to-local backup, disk image management, remote watchers, full remote filesystem browser, multi-user collaboration, password authentication, versioning/recovery, arbitrary shell hooks/rsync options, automatic mirror deletion, atomic release switching, app store monetization, and iOS/iPadOS support. Future features require separate approval.
