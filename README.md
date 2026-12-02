![ArrrSync app icon](ArrrSync/Assets.xcassets/AppIcon.appiconset/ship-128.png)

# ArrrSync

ArrrSync is a macOS app for publishing local folders to a server over SSH with rsync. Use it to upload a static site, preview file changes before publishing, or keep a remote directory updated from the menu bar.

- Preview uploads with an rsync dry run and approve the changes before sending files.
- Upload manually, on local changes, or at a set interval.
- Authenticate with your OpenSSH configuration, the 1Password SSH agent, or a custom agent socket.

## Build from source

You’ll need macOS 15 or later, Xcode 16 or later with Swift 6, and rsync 3.x on both your Mac and the server. The server must be reachable over SSH and have rsync available to noninteractive SSH sessions. On your Mac, you can install rsync with `brew install rsync`.

```sh
git clone https://github.com/ericcirone/ArrrSync.git
cd ArrrSync
./script/build_and_run.sh
```

The script builds and opens the Debug app. You can also open `ArrrSync.xcodeproj` in Xcode and run the **ArrrSync** scheme.

## Upload your first folder

1. Select **New Job**, name the job, and choose a local folder.
2. Enter a hostname or SSH alias and the absolute path to an existing writable server directory, such as `/srv/example-website`. Supply a username or port if your SSH configuration needs one.
3. Choose your SSH agent, select **Test Connection**, and save the job once the connection is verified.
4. Select **Preview Changes**, review the destination and planned changes, then select **Upload**. ArrrSync runs a fresh dry run before uploading and asks you to approve again if the plan changes.
5. To automate future uploads, choose **On local changes** or **Every N minutes** in the job settings and turn on **Enable automatic uploads**. Closing the main window keeps ArrrSync running in the menu bar. Quitting stops it. To hide the Dock icon, turn on **Show in menu bar only** in Settings. ArrrSync then starts with only its menu bar icon. Choose **Show Main Window** there, or open ArrrSync again from Finder, to bring up the main window.

ArrrSync copies new and changed files. It can overwrite server-side edits, and it keeps files that exist only on the server. It skips special files. Symlinks are skipped by default. To include them, set **Symlinks** in the job editor to **Upload as links**, which recreates each link on the server pointing to the same target, or **Follow links**, which uploads the files and folders the links point to. The preview blocks an upload when a server path is a different kind of item, for example a symlink where a file would go. Use rsync exclude patterns such as `.git/` to skip files or folders; lines starting with `#` are comments. New jobs start with recommended patterns that skip macOS and Windows metadata (`.DS_Store`, `._*`, `Thumbs.db` and similar), unfinished downloads, lock files and `node_modules/` folders. Delete the `node_modules/` line if your server needs those folders uploaded rather than installed there. Select **Add Recommended** in an existing job to add any that are missing. Excluded files already on the server are left in place.

To watch a preview or upload as it runs, select **View Log** next to the job's progress, or **View Live Log** in the menu bar. The log shows each step, the exact rsync command, every itemized change, rsync's progress every two seconds, its summary, and any warnings it prints. Select **Copy** to copy it. The log stays in memory until the next operation starts and is never written to disk.

## SSH setup and troubleshooting

ArrrSync has built-in help with step-by-step setup and an explanation of each message. Open it from **Help → ArrrSync Help** (⌘?), the **?** buttons in the job editor and Settings, **ArrrSync Help…** in the menu bar icon’s menu (handy in menu bar only mode), or the Help section at the bottom of Settings.

**SSH configuration** uses system OpenSSH and your SSH configuration. To use 1Password, enable its SSH agent and choose **1Password** in the job editor. **Custom socket** accepts an absolute or home-relative path. [1Password SSH agent setup](https://developer.1password.com/docs/ssh/agent/)

- **Unknown host** — Select **Review Server Key** after testing the connection. Compare the fingerprint ArrrSync shows with the one from your server operator or hosting provider, then select **Trust and Test Again**. ArrrSync keeps trusted keys in its own file (`~/Library/Application Support/ArrrSync/known_hosts`), so this works even if your SSH config sets `UserKnownHostsFile /dev/null`, and your `~/.ssh/known_hosts` is left unchanged. You can also connect once in Terminal using the same alias, username and port. ArrrSync never offers to replace a changed key. Investigate any changed key with the operator.
- **macOS blocked access** — If you denied a folder or the 1Password agent earlier, macOS won’t ask again. Select **Open Privacy Settings** and turn on ArrrSync under Full Disk Access. Apps can’t grant this access to themselves.
- **Approval needed** — 1Password asks again for approval after it locks, so an automatic upload can find it locked. ArrrSync then holds that job’s automatic uploads instead of retrying, keeps the job enabled, and shows **Attention**. With notifications on (Settings → General), it sends a notification with an **Upload Now** button: choose it, and ArrrSync comes to the front and runs the upload so 1Password can ask you to unlock and approve. New installs show ArrrSync’s notifications as Alerts, which stay on screen until you dismiss them. If yours disappear on their own, select **Notification Settings…** in Settings → General and set the style to Alerts. ArrrSync can tell 1Password is waiting only after an automatic upload has waited for it, 45 seconds by default. To be notified sooner, lower **Automatic uploads wait** in Settings → SSH. Manual uploads always wait 45 seconds so there’s time to approve. Running the job yourself also resumes automation. To be asked less often, adjust 1Password’s auto-lock and SSH key approval settings, or use a key that doesn’t need approval for unattended uploads.
- **Network problems** — Automatic uploads that can’t reach the server retry after 30 seconds, 2 minutes and 5 minutes, then wait for the next change or interval. When your Mac joins another network or a VPN connects, ArrrSync waits about 10 seconds and tries those jobs again, at most once a minute. This helps with servers you can reach only over a VPN. Other failures still turn the job’s automatic uploads off.
- **Authentication failed** — Check the selected agent, unlock it, and approve the request. If a server limits offered keys, select the correct public identity in your SSH config. Interactive password fallback is disabled.
- **Directory changed or unavailable** — Verify the mount, directory owner, physical path and permissions. Reselect a replaced local directory and explicitly test and save the reviewed destination. Read, traversal and write checks during validation cannot predict disk-full errors or per-file ACLs.
- **Partial, canceled or interrupted** — Inspect Activity, correct the cause and preview again. Completed files can remain on the server. A transfer cancellation terminates the app-owned process group.
- **Corrupt library** — Quit the app and preserve the damaged file. Inspect the previous snapshot in `~/Library/Application Support/ArrrSync/library.previous.json`. Restore a verified copy as `library.json` after setting `paused` to true. Review jobs before resuming.

## Development

Run the test suite with `./script/test.sh`. See the [verification report](TEST_REPORT.md) for the SSH loopback test, test results, and release checks. See [ENGINE.md](ENGINE.md) for transfer and scheduling behavior.

## License

ArrrSync is available under the [MIT License](LICENSE).
