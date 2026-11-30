# Acceptance and test plan

Use temporary directories and a disposable SSH server (local VM/container or isolated test host with temporary users and keys). Never run deletion tests on a user's real data. Unit tests use a fake process runner with recorded rsync output; integration tests execute real compatible rsync/OpenSSH. UI tests can use injected fixtures, but shipping app must use real services. Mac-specific launch/login/agent behavior needs manual or real-Mac testing; mark unverified if unavailable.

## Must-pass checklist

| Test | Coverage | Expected outcome |
|---|---|---|
| AT-01 | J-01–05 | Create/edit/duplicate/delete job, restart; settings restored, source/server untouched by deleting config. |
| AT-02 | S-06–07 | Missing/incompatible local or remote rsync produces actionable setup error, no transfer. Finder launch finds Homebrew path. |
| AT-03 | S-01–05 | Standard SSH config alias, custom username/port, normal key/agent work; no password prompt fallback. |
| AT-04 | S-02–03 | Real 1Password agent tested from Finder launch, socket path with spaces, user approval/denial and locked/missing agent; no master password request. |
| AT-05 | S-05 | Unknown and changed host key both block; known_hosts untouched. |
| AT-06 | J-04, S-04 | Missing, inaccessible, non-directory or unsafe remote root blocks. Connection test does not create/modify files. |
| AT-07 | T-01–02 | New, nested, empty and changed content uploaded under destination root without extra wrapper. Unchanged files skipped. |
| AT-08 | T-03–05 | Dry-run reports additions/updates and leaves all source/destination file content and relevant metadata unchanged; manual approve required. |
| AT-09 | T-08–09 | Destination-only file survives copy run; excluded file survives; no source deletion. Type-conflict scenarios block and report. |
| AT-10 | T-09 | Nested excludes, directory patterns, spaces and Unicode rules behave same in preview and real run. |
| AT-11 | T-02, SEC | Spaces, quotes, Unicode and leading dashes in names and paths handled correctly; newline/tab child paths safe or flagged; shell metacharacters never execute. |
| AT-12 | T-02 | Symlinks, special files and out-of-root targets not traversed; warnings shown. |
| AT-13 | T-06–07 | Large file upload UI responsive, progress truthful, cancel kills only own process tree, retry reconciles partial transfer. |
| AT-14 | T-10, H-01 | Network drop, disk full, permissions, exit 23/24, timeout and cancellation are not success; history records outcome. |
| AT-15 | SEC | Local drive disconnected/replaced, source directory changed, remote symlink/canonical path changed: fail safely before transfer. |
| AT-16 | SEC | Change source/destination/config after preview: fresh preview required if plan changed; no stale approval. |
| AT-17 | A-01–04 | Multiple local events debounce into one job, changes mid-transfer schedule at most one follow-up, global queue remains serial. |
| AT-18 | A-01, A-08 | Interval runs on cadence; sleep/wake and restart coalesce/reconcile; no claim of background operation after quit. |
| AT-19 | A-05–07 | Source deletion during automation leaves remote file; pause/disable blocks queued auto work; retry bounded and auth errors require attention. |
| AT-20 | A-09–11 | Menu bar works after window closed, login item status accurate, notifications respect permissions. |
| AT-21 | H-01–05 | History persists and prunes; logs are bounded and redacted; no secrets in configs/logs. |
| AT-22 | Nonfunctional | 100k-file fixture preview and large transfer keep UI responsive; results streamed/paginated; document actual test machine and findings. |
| AT-23 | UI | Light/dark, VoiceOver, keyboard navigation, validation, empty state, no inert buttons. |
| AT-24 | Persistence | Corrupt config and crash mid-job recover safely; interrupted jobs not marked success; invalid jobs don't auto-run. |
| AT-25 | B-01–05 | Exact ArrrSync spelling throughout visible UI, About and build product; tagline in onboarding/About; original nautical identity and accessible light/dark and menu bar states; no ambiguous themed transfer or deletion actions. |

## Mirror gate (only if shipped)

- M-01: Copy never uses deletion flags; mirror only explicitly selected and approved manually.
- M-02: Mirror removes only expected extras, retains excluded paths, does not modify source.
- M-03: Empty source, all-excluded source, root destination, missing volume, changed canonical identity, remote permission errors and invalid preview all block mirror.
- M-04: 101 planned deletions blocks the run. Exact approved count and hard 100 cap are enforced; zero deletion never becomes unlimited on old rsync. Limit exit status reported as partial, not success.
- M-05: Remote plan changes after approval (including new deletion or type conflict) require new approval; parser ambiguity blocks mirror. Exercise filename escapes.
- M-06: No automation, batch action, menu bar action or retry can activate mirror. First-use typed destination and subsequent per-run approvals required.
- M-07: Verify destination races are described accurately; no claim that a dry-run and live transfer are transactional.

If any mirror gate fails or is unverified, hide/disable Mirror in the release, and document it as deferred. A safe copy-only MVP is a valid result.

## Release definition of done

Build and test on macOS 15+ with a real SSH endpoint in isolation; verify Finder launch, 1Password agent flow, local copy/preview, cancellation, automation, no unexpected network traffic, no data-loss regression. Document OS and rsync versions, test failures and limitations. Provide working build instructions. Do not claim notarization, signing or App Store readiness unless actually completed. No demo data by default.
