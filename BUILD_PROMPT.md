# ArrrSync — prompt for the coding AI

You are a senior macOS software engineer. Build the complete working MVP described in this package. Read README.md, REQUIREMENTS.md, UI.md, ENGINE.md, ACCEPTANCE.md, BRAND.md and REFERENCES.md before writing code. Requirements and safety constraints take precedence over convenience and sample data. Do not reproduce DropSync branding or proprietary assets.

Goal: build ArrrSync (“Ship your files.”), a small, polished native Mac utility that lets me select a local folder, configure an SSH destination, preview changes and push the contents using rsync, manually or automatically. It should feel like a lightweight Mac utility, not an enterprise backup application. I use 1Password's SSH agent, so the app must work when launched from Finder without requiring a shell session, and must never ask for my 1Password master password.

## Execution instructions

- Inspect the repository and build environment first. If empty, create a standard Xcode macOS application project (Swift 6 / SwiftUI, macOS 15 minimum) with app and test targets. Use AppKit only when needed. Keep dependencies minimal. Use the exact display name ArrrSync (three Rs) for the app, Xcode target, product and user-facing references. Keep the final bundle identifier configurable; do not claim a domain or publisher identity. Follow BRAND.md for a subtle nautical theme and original icon; functional labels and safety warnings must remain clear.
- Keep the application local-first with no account, backend, telemetry, web UI, or unnecessary daemon. Use direct distribution for MVP. Do not enable App Sandbox until agent and folder access are explicitly validated; retain hardened runtime for distribution. Do not request Full Disk Access by default.
- Establish a clear domain model and testable interfaces for persistence, SSH, rsync, job scheduling and process execution. No shell script concatenation, except carefully quoted fixed remote command templates where SSH requires a remote shell.
- Implement in vertical slices; run builds and tests after each slice. Use mock process runners and a disposable SSH integration environment. Never target an existing user server or production path without explicit permission. Do not install packages or change global SSH configuration automatically.
- Deliver real working behavior, not placeholder buttons, static previews, or mocked success in the shipping app. If a feature cannot be tested in the environment, explicitly report it as unverified and provide a manual verification procedure. Do not claim the product is release-ready until safety gates pass.
- Keep a short implementation log mapping requirement IDs to code and tests. Document decisions where the spec leaves implementation freedom. Ask only for genuinely blocking decisions; otherwise use the specified defaults.

## Implementation order

1. Project scaffold, model, persistence, and job editor; local folder picker and engine discovery.
2. SSH host/agent setup, connection test, preflight, and test fixtures.
3. Non-destructive preview and upload engine; live progress, cancellation, logs and error classification.
4. Jobs list, detail view and preview UI; robust status transitions and run history.
5. File-change and interval automation, menu bar, pause, login item and wake handling.
6. Manual-only mirror mode (only after non-destructive mode and safety tests pass). Do not expose it until its gate is complete.
7. Apply ArrrSync branding, polish, accessibility, integration tests and packaging notes.

## Deliverables

- Xcode project and source code, buildable app, unit and integration tests.
- Original app icon asset (or explicitly documented provisional icon), and developer README with build/run steps and rsync prerequisites, first-run instructions, SSH/1Password setup and troubleshooting.
- Test report and list of unverified features or known limitations.
- No paid services or credentials required for unit tests. Integration tests must use temporary files and a disposable server fixture.

Start by presenting a concise implementation plan, then proceed to implement it. Do not stop after generating a plan. Prioritize the simplest reliable implementation over speculative features.
