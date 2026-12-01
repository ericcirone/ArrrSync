# ArrrSync — UI specification

Use native SwiftUI/AppKit controls and SF Symbols. Native macOS styling, system accent for standard controls, responsive layout, restrained nautical branding per BRAND.md. Do not clone DropSync's branding. Display name: ArrrSync. Use the tagline “Ship your files.” in About and onboarding; keep it out of dense operational screens. Main window minimum approximately 780 × 480, default 960 × 640. Support dark mode and keyboard access. Use real states, not sample counts in production.

## Main window

```text
┌───────────────────────────────────────────────────────────────────┐
│ ArrrSync                       [+ New Job] [Activity] [Settings]│
├──────────────────┬────────────────────────────────────────────────┤
│ VOYAGES (JOBS)   │ Website                                         │
│ ● Website        │ Local folder                                    │
│ ○ Documentation  │ ~/Projects/site/dist                  [Choose]  │
│ ! Assets         │                 ↓ Upload only                   │
│                  │ Server directory                                │
│                  │ deploy@web.example.com:/srv/site       [Edit]    │
│                  │                                                 │
│                  │ Automation: On local changes       [Enabled]    │
│                  │ Last upload: Today, 10:42 AM · Success           │
│                  │ Exclusions: 3 rules             [Edit settings] │
│                  │                                                 │
│                  │ [Preview Changes]             [Upload Now]     │
│                  │ Captain’s Log (recent activity)                  │
│                  │ 10:42 AM    Success     12 files updated         │
│                  │ 10:20 AM    No changes                          │
├──────────────────┴────────────────────────────────────────────────┤
│ Idle                                      Automation enabled      │
└───────────────────────────────────────────────────────────────────┘
```

Sidebar rows show name, status icon and optional short status text. Context menu: Preview, Upload, Edit, Duplicate, Delete. Selecting a job shows source, destination, automation state, last result, recent activity and actions. No dual-pane file browser required. First launch empty state: “Ship your files.” followed by “Keep a local folder up to date on your server.” and New Job. Use Voyages and Captain’s Log as secondary thematic headings, with plain-language context. Keep Upload Now and Preview Changes explicit; optional Set Sail copy must not bypass preview or imply a different operation. Show engine prerequisite banner only when needed.

## New/Edit Job sheet

Use a Form with sections rather than a multi-page wizard. Required fields are marked. Do not test or run automatically while editing.

- Name; local folder chooser (path read-only, change via picker).
- Connection: SSH alias OR host; optional username/port; Agent: SSH configuration (default), 1Password, Custom socket. Remote absolute folder path. Test Connection button and inline status. Provide connection diagnostics link. Never ask for master password. If host unknown, show how to verify and enroll it in OpenSSH.
- Upload: Copy (add/update) explanation; mirror available only when implemented/tested and via distinct manual action. Preserve permissions, compression, checksum optional. Exclusion text editor (one pattern per line) and optional preset buttons that append visible rules: macOS junk `.DS_Store`, development `.git/`, `node_modules/`; do not apply by default. Preview or upload requires saved validated configuration.
- Automation: Manual / On local changes / Interval. On-change debounce 5s default; no advanced control needed. Interval stepper, minutes. Disabled until validated. Copy-only reminder.
- Cancel / Save. Changing endpoint, engine or credential settings invalidates previous connection status and pauses automation until retested. Show validation errors near fields.

## Preview sheet

```text
Preview — Website
Local: ~/Projects/site/dist  →  deploy@web.example.com:/srv/site
Copy mode · 14 planned changes · Estimated logical file size 2.4 MB
[Search] [All / New / Updated / Metadata / Other / Deletions]
+ New          assets/logo.svg
~ Updated      index.html
~ Updated      css/main.css
...
[Cancel]                                            [Upload 14 changes]
```

Show path, action, size if known and warning details. A preview can be refreshed; it is not a promise of unchanged server state. No changes: dismiss/refresh only. For mirror, separate action with red destructive emphasis, destination and deletion count, explicit typed confirmation of destination on first use, and no approval if any safety condition fails. No per-file staging required.

## Running state / history

Replace Upload action with progress + Cancel while running. Show phase (connecting, scanning, uploading, finalizing), elapsed time and current file when available. Use indeterminate progress for scan or untrustworthy totals. Allow other jobs to queue. Recent history opens a global Activity window, filterable by job/result. Selecting a run shows summary, logs and Copy Diagnostics. Use status labels: Not run, Ready, Queued, Previewing, Uploading, Success, No changes, Warning, Failed, Canceled, Attention, Paused. Distinguish last run outcome from current phase and automation state.

## Menu bar

```text
ArrrSync — Idle
────────────────────
Website           Ready       > Preview / Upload / Open Job
Documentation     Paused      > ...
Assets            Attention   > ...
────────────────────
Upload All (Copy mode)
Pause Automatic Uploads
Captain’s Log (Activity)…
Open ArrrSync
Settings…
Quit
```

Upload All queues validated jobs in copy mode; show one clear confirmation summarizing destinations and overwrite behavior, then per-job preview or non-destructive batch review. Never run mirror from menu bar. Opening main window should activate app. Quit with active work offers cancel-and-quit or stay; explain interrupted files may remain. Closing main window must not quit or stop monitoring.

## Help

A Help window with searchable topics in three groups: Set Up (getting started, rsync, SSH connection, host keys, 1Password, other agents, server folder), Use ArrrSync (what gets uploaded, preview and upload, automatic uploads, notifications, menu bar) and Fix Problems (troubleshooting by message, macOS permissions, privacy and safety). Pages use plain language, numbered steps, copyable commands and buttons that open the relevant System Settings pane. Reach it from the Help menu (⌘?), the main window toolbar, the menu bar menu (needed in menu bar only mode), Settings and the ? buttons on job editor and Settings sections. Keep its text in step with labels, messages and behavior.

## Settings

General (launch at login, notifications, history retention), Engine (detected rsync path/version, select executable, rescan), SSH (default agent, how long automatic uploads wait for the server and agent, test socket status, setup help). Provide obvious setup guidance for missing dependencies. No hidden privileged helper or Full Disk Access requests by default.
