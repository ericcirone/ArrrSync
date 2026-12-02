import Foundation

/// One piece of a help page. Prose supports inline Markdown: **bold**, *italic* and `code`.
enum HelpBlock: Hashable {
    case text(String)
    case heading(String)
    case steps([String])
    case bullets([String])
    /// Monospaced text with a Copy button, for commands and configuration.
    case code(String)
    case note(String)
    case action(String, HelpAction)
    case related([HelpTopic])
}

/// Buttons on help pages that open the place where a setting is changed.
enum HelpAction: Hashable {
    case settings, fullDiskAccess, localNetwork, notifications, loginItems
}

enum HelpTopic: String, CaseIterable, Identifiable, Hashable {
    case gettingStarted, rsync, connection, hostKeys, onePassword, agents, serverFolder
    case whatUploads, previewUpload, automation, notifications, menuBar
    case permissions, troubleshooting, privacy
    var id: String { rawValue }

    static let groups: [(name: String, topics: [HelpTopic])] = [
        ("Set Up", [.gettingStarted, .rsync, .connection, .hostKeys, .onePassword, .agents, .serverFolder]),
        ("Use ArrrSync", [.whatUploads, .previewUpload, .automation, .notifications, .menuBar]),
        ("Fix Problems", [.troubleshooting, .permissions, .privacy]),
    ]

    var title: String {
        switch self {
        case .gettingStarted: "Getting Started"
        case .rsync: "Install rsync"
        case .connection: "SSH Connection"
        case .hostKeys: "Server Host Keys"
        case .onePassword: "1Password SSH Agent"
        case .agents: "Other SSH Agents"
        case .serverFolder: "Server Folder"
        case .whatUploads: "What Gets Uploaded"
        case .previewUpload: "Preview and Upload"
        case .automation: "Automatic Uploads"
        case .notifications: "Notifications"
        case .menuBar: "Menu Bar and Dock"
        case .permissions: "macOS Permissions"
        case .troubleshooting: "Troubleshooting"
        case .privacy: "Privacy and Safety"
        }
    }

    var symbol: String {
        switch self {
        case .gettingStarted: "sailboat"
        case .rsync: "shippingbox"
        case .connection: "network"
        case .hostKeys: "checkmark.shield"
        case .onePassword: "key"
        case .agents: "person.badge.key"
        case .serverFolder: "externaldrive.connected.to.line.below"
        case .whatUploads: "doc.on.doc"
        case .previewUpload: "eye"
        case .automation: "clock.arrow.2.circlepath"
        case .notifications: "bell"
        case .menuBar: "menubar.rectangle"
        case .permissions: "lock"
        case .troubleshooting: "wrench.and.screwdriver"
        case .privacy: "hand.raised"
        }
    }

    /// Everything on the page, for search.
    var searchText: String {
        ([title] + blocks.flatMap { block -> [String] in
            switch block {
            case .text(let s), .heading(let s), .code(let s), .note(let s), .action(let s, _): [s]
            case .steps(let items), .bullets(let items): items
            case .related: []
            }
        }).joined(separator: "\n")
    }

    var blocks: [HelpBlock] {
        switch self {
        case .gettingStarted: [
            .text("ArrrSync uploads a folder on your Mac to a folder on your server over SSH, using rsync. It previews every change first and never deletes anything on the server."),
            .heading("Before you begin"),
            .bullets([
                "rsync 3.x from Homebrew on this Mac. See **Install rsync**.",
                "rsync 3.x on the server, which must run GNU/Linux or macOS.",
                "SSH access to the server with a key, through your SSH configuration, 1Password or another SSH agent. ArrrSync doesn’t sign in with passwords.",
                "An existing folder on the server that your account can write to.",
            ]),
            .text("Check that you can connect in Terminal first. If `ssh you@server.example.com` signs in without asking for a password, ArrrSync can connect too."),
            .heading("Set up your first job"),
            .steps([
                "In the main window, select **New Job** (+).",
                "Enter a job name and choose the local folder.",
                "Enter the server’s host name or SSH alias, and a username and port if your SSH configuration doesn’t set them.",
                "Choose the **SSH agent** that holds your key. Keep **SSH configuration** unless you use 1Password or a custom agent.",
                "Enter the absolute server directory, for example `/var/www/example.com`.",
                "Select **Test Connection**. If ArrrSync doesn’t recognize the server yet, select **Review Server Key…** and compare the fingerprint before you trust it.",
                "When the connection is verified, select **Save**.",
                "Select **Preview Changes** to see what would upload, then select **Upload** to approve.",
            ]),
            .heading("Upload automatically"),
            .text("Edit the job, choose **On local changes** or **Every N minutes**, turn on **Enable automatic uploads**, and save. Turn on **Launch at login** in Settings so uploads keep running after you restart."),
            .related([.rsync, .connection, .hostKeys, .automation]),
        ]

        case .rsync: [
            .text("ArrrSync needs upstream rsync 3.x on both computers. macOS includes a different program, openrsync, at `/usr/bin/rsync`. ArrrSync doesn’t support it."),
            .heading("On this Mac"),
            .steps([
                "Install Homebrew from brew.sh if you don’t have it.",
                "In Terminal, run the command below.",
                "In ArrrSync, open Settings and select **Rescan** under **rsync engine**. It should show the path and version, for example `/opt/homebrew/bin/rsync · 3.4.1`.",
            ]),
            .code("brew install rsync"),
            .text("ArrrSync looks in `/opt/homebrew/bin`, then `/usr/local/bin`, then `/usr/bin`. To use another copy, select **Select Executable…** in Settings. Changing the executable means testing each job again."),
            .action("Open Settings", .settings),
            .heading("On the server"),
            .text("Install rsync with the server’s package manager, so it’s found by commands that run over SSH:"),
            .code("sudo apt install rsync     # Debian, Ubuntu\nsudo dnf install rsync     # Fedora, Red Hat\nsudo apk add rsync         # Alpine"),
            .text("Then check it from your Mac. The second line must show version 3 or later:"),
            .code("ssh you@server.example.com 'command -v rsync; rsync --version | head -n 1'"),
            .note("If rsync works when you sign in but ArrrSync says it’s missing, it’s installed in a folder that only your interactive shell adds to its PATH. Install it from the package manager, or ask your hosting provider."),
            .related([.gettingStarted, .troubleshooting]),
        ]

        case .connection: [
            .text("ArrrSync uses the system’s OpenSSH (`/usr/bin/ssh`) and your SSH configuration in `~/.ssh/config`, so host aliases, users, ports, ProxyJump and IdentityFile work the same way they do in Terminal."),
            .heading("The connection fields"),
            .bullets([
                "**Host or SSH alias**: a host name such as `server.example.com`, an IPv4 address, or a Host alias from `~/.ssh/config`. For an IPv6 address, create an alias for it.",
                "**Username**: optional. Leave it empty to use the User from your SSH configuration, or your Mac username.",
                "**Port**: optional. Leave it empty to use the Port from your SSH configuration, or 22.",
                "**SSH agent**: where your key comes from. **SSH configuration** does whatever your configuration says. **1Password** uses the 1Password SSH agent. **Custom socket** uses the agent at the path you enter.",
                "**Absolute server directory**: the folder on the server that receives the files. See **Server Folder**.",
            ]),
            .heading("Use an SSH alias"),
            .text("An alias keeps the details in one place, and Terminal and ArrrSync share it. Add an entry like this to `~/.ssh/config`:"),
            .code("Host mysite\n    HostName server.example.com\n    User deploy\n    Port 22\n    IdentityFile ~/.ssh/id_ed25519\n    IdentitiesOnly yes"),
            .text("Then enter `mysite` as the host and leave the username and port empty. Check it in Terminal with `ssh mysite`."),
            .heading("Keys, not passwords"),
            .text("ArrrSync signs in with SSH keys only. It never asks for a password, so a server that only accepts passwords can’t be used. To set up a key, run these in Terminal once. The second command asks for your server password and adds the key to the server:"),
            .code("ssh-keygen -t ed25519\nssh-copy-id -i ~/.ssh/id_ed25519.pub deploy@server.example.com"),
            .text("If your key has a passphrase, keep it in the macOS keychain so ssh doesn’t need to ask. Add `UseKeychain yes` and `AddKeysToAgent yes` to the host’s entry, then run `ssh-add --apple-use-keychain ~/.ssh/id_ed25519` once."),
            .heading("What Test Connection checks"),
            .bullets([
                "It signs in with your key and verifies the server’s host key.",
                "It finds rsync 3.x on the server.",
                "It checks that the server directory exists and that you can read it, write to it and open it.",
                "It records the directory’s identity, so later uploads can tell if the folder was moved or replaced.",
            ]),
            .text("Testing doesn’t create or change files. Changing the host, username, port, agent or server directory means testing again."),
            .heading("Servers on your local network"),
            .text("macOS asks whether ArrrSync may find and connect to devices on your local network. Select **Allow**. If you selected **Don’t Allow**, turn ArrrSync on in Privacy & Security → Local Network."),
            .action("Open Local Network Settings", .localNetwork),
            .related([.hostKeys, .onePassword, .agents, .serverFolder]),
        ]

        case .hostKeys: [
            .text("A host key proves you’re connecting to your server and not to something pretending to be it. ArrrSync checks it on every connection, and never connects to a server it doesn’t recognize or whose key changed."),
            .heading("Trust a new server"),
            .steps([
                "Select **Test Connection**. ArrrSync says this Mac doesn’t recognize the server’s host key yet.",
                "Select **Review Server Key…**. ArrrSync shows the key’s SHA256 fingerprint.",
                "Compare it with the fingerprint in your hosting provider’s control panel, or ask the server’s administrator to run the command below on the server.",
                "If they match, select **Trust and Test Again**. If they don’t, select **Cancel** and contact the administrator.",
            ]),
            .code("ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub"),
            .text("ArrrSync saves keys you trust in its own file, `~/Library/Application Support/ArrrSync/known_hosts`. It doesn’t change `~/.ssh/known_hosts`. Servers you already trust in Terminal work without this step."),
            .text("You can also trust a server from Terminal: connect once with the same alias, username and port, compare the fingerprint ssh shows, and type `yes`."),
            .heading("When a key changes"),
            .text("If the server’s key is different from the one you trusted, ArrrSync stops with “Host key verification failed.” This happens when a server is reinstalled or moved, but it can also mean someone is intercepting the connection. ArrrSync never replaces a changed key for you."),
            .steps([
                "Ask the server’s administrator or hosting provider whether the key changed, and get the new fingerprint.",
                "Remove the old key. Use the first command for keys trusted in Terminal, the second for keys trusted in ArrrSync.",
                "Select **Test Connection** and trust the new key after comparing fingerprints.",
            ]),
            .code("ssh-keygen -R server.example.com\nssh-keygen -R server.example.com -f ~/Library/Application\\ Support/ArrrSync/known_hosts"),
            .note("For a server on a port other than 22, the name in known_hosts looks like `[server.example.com]:2222`. Use that form with `-R`."),
            .related([.connection, .troubleshooting]),
        ]

        case .onePassword: [
            .text("1Password can store your SSH key and sign in for you, so the private key never leaves 1Password."),
            .heading("Set up"),
            .steps([
                "In 1Password, open Settings → Developer and turn on **Use the SSH Agent**.",
                "Store your SSH key in 1Password. By default the agent offers keys from your Personal, Private or Employee vault.",
                "Add the key’s public key to `~/.ssh/authorized_keys` on the server, if it isn’t there yet. 1Password can copy the public key for you.",
                "In the job, set **SSH agent** to **1Password** and select **Test Connection**.",
                "If macOS asks whether ArrrSync may access data from other apps, select **Allow**.",
                "1Password asks you to approve ArrrSync’s use of the key. Approve it.",
            ]),
            .text("You can keep **SSH agent** set to **SSH configuration** instead, and point the host at 1Password in `~/.ssh/config`:"),
            .code("Host mysite\n    IdentityAgent \"~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock\""),
            .heading("Approvals and automatic uploads"),
            .text("1Password asks again after it locks. It doesn’t show its prompt for a request from an app in the background, so an automatic upload can’t ask on its own. When that happens:"),
            .bullets([
                "ArrrSync puts that job’s automatic uploads on hold. The job stays enabled and shows **Attention**.",
                "If notifications are on, you get a notification with **Upload Now**. Choose it, and ArrrSync comes to the front and runs the upload so 1Password can ask you to unlock and approve.",
                "Running the job yourself, or editing it, also resumes its automatic uploads.",
                "ArrrSync can tell 1Password is waiting only after the time in Settings → SSH → **Automatic uploads wait**, 45 seconds by default. Lower it to get the notification sooner. Manual uploads always wait 45 seconds, which leaves time to approve.",
            ]),
            .action("Open Settings", .settings),
            .heading("Fewer prompts"),
            .bullets([
                "In 1Password, lengthen auto-lock in Settings → Security, and choose how long SSH key approvals last in Settings → Developer.",
                "For uploads that must run unattended, use a separate key file through **SSH configuration**, with its passphrase kept in the macOS keychain. See **SSH Connection**.",
            ]),
            .heading("If macOS blocked access"),
            .text("If you selected **Don’t Allow** when macOS asked about data from other apps, macOS won’t ask again. Turn ArrrSync on in Privacy & Security → Full Disk Access, then test again."),
            .action("Open Full Disk Access Settings", .fullDiskAccess),
            .related([.notifications, .automation, .agents]),
        ]

        case .agents: [
            .text("An SSH agent holds your keys and signs in for ssh. ArrrSync can use the agent from your SSH configuration, 1Password, or any agent with a socket."),
            .bullets([
                "**SSH configuration** uses the agent and IdentityFile settings in `~/.ssh/config`, and otherwise the macOS agent. Keys you add with `ssh-add --apple-use-keychain` are available after restarts.",
                "**Custom socket** uses the agent at the path you enter. Paths can start with `~`. For example, Secretive’s agent is at `~/Library/Containers/com.maxgoedjen.Secretive.SecretAgent/Data/socket.ssh`.",
            ]),
            .text("For **1Password** and **Custom socket**, ArrrSync first asks the agent which keys it has, and tells you if the agent can’t be reached or has no keys."),
            .heading("Too many keys"),
            .text("Servers allow only a few attempts. If your agent holds many keys, the server may reject the connection before it gets to the right one. Tell ssh which key to use for this server. For a key in an agent, the public key file is enough:"),
            .code("Host mysite\n    HostName server.example.com\n    IdentityFile ~/.ssh/mysite.pub\n    IdentitiesOnly yes"),
            .heading("Keys that need a touch or approval"),
            .text("Agents that ask for Touch ID or a hardware key tap can’t ask while ArrrSync works in the background. Automatic uploads put the job on hold and notify you, the same as with 1Password."),
            .related([.connection, .onePassword]),
        ]

        case .serverFolder: [
            .text("The server directory is the folder that receives your files. ArrrSync checks it carefully, because uploading to the wrong folder can overwrite files."),
            .heading("Requirements"),
            .bullets([
                "An absolute path below a top-level folder, such as `/var/www/example.com` or `/home/deploy/site`. ArrrSync refuses `/` and top-level folders such as `/etc` or `/home`.",
                "No trailing slash, and no `.` or `..` in the path.",
                "The folder must already exist. ArrrSync doesn’t create it.",
                "Your account must be able to read it, write to it and open it.",
                "The physical path. Your home folder itself, and paths that go through a symlink, are refused. Run `pwd -P` inside the folder on the server to see its physical path.",
                "The server runs GNU/Linux or macOS. Your login shell can be anything, including bash, zsh or fish.",
                "Each job needs its own folder. Two jobs can’t use the same folder, or folders inside each other.",
            ]),
            .text("To create the folder and check it, sign in to the server and run:"),
            .code("mkdir -p /var/www/example.com\ncd /var/www/example.com && pwd -P && ls -ld ."),
            .heading("If the folder is replaced"),
            .text("ArrrSync remembers the folder’s identity. If it’s deleted and created again, moved, or replaced with a symlink, uploads stop with “The endpoint, directory identity or rsync version changed.” Edit the job, check the path, and select **Test Connection**. Updating rsync on either computer has the same effect."),
            .heading("Messages when you sign in"),
            .text("If the server’s shell startup files print text, such as a welcome banner or `echo` in `.bashrc`, ArrrSync can’t read the server’s replies. Print messages only in interactive shells, for example by moving them to `.bash_profile`."),
            .related([.connection, .whatUploads, .troubleshooting]),
        ]

        case .whatUploads: [
            .text("ArrrSync copies new and changed files from your folder to the server. It never deletes anything on the server."),
            .bullets([
                "New local files are added to the server.",
                "Changed local files replace the server copies. This can overwrite edits made directly on the server.",
                "Files that exist only on the server are kept, including files you deleted locally.",
                "Excluded files aren’t uploaded, and their server copies are left alone.",
                "Special files such as sockets and devices are skipped.",
                "If a server path is a different kind of item than the local one, such as a folder where a file would go, or a symlink, the upload is blocked until you fix it on the server.",
            ]),
            .heading("Upload options"),
            .bullets([
                "**Preserve permissions** copies each file’s permission settings. When it’s off, new files get the server’s default permissions.",
                "**Use compression** compresses data in transit. It helps on slow connections with text files, and does little for images, video or archives.",
                "**Compare checksums** compares file contents instead of size and modification time. It finds every change but reads every file on both computers, so it’s slower.",
                "**Symlinks**: **Skip** leaves symlinks out and lists them as skipped. **Upload as links** recreates each link on the server, pointing to the same target. **Follow links** uploads the files and folders the links point to.",
            ]),
            .heading("Exclude patterns"),
            .text("Enter one rsync exclude pattern per line. Lines that start with `#` are comments. Spaces count as part of a pattern."),
            .code("# Version control\n.git/\n# Build output\ndist/\n# Log files anywhere\n*.log\n# Only the drafts folder at the top\n/drafts/"),
            .bullets([
                "A pattern without a slash matches a name anywhere, for example `*.log` or `.DS_Store`.",
                "A trailing `/` matches folders only.",
                "A leading `/` matches only at the top of the local folder.",
                "`*` matches within a name. `**` also matches across folders.",
            ]),
            .text("New jobs start with recommended patterns for macOS and Windows metadata (`.DS_Store`, `._*`, `Thumbs.db` and similar), unfinished downloads, lock files and `node_modules/` folders. Select **Add Recommended** in a job to add any that are missing. If your server needs `node_modules` uploaded rather than installed there, delete that line."),
            .related([.previewUpload, .serverFolder]),
        ]

        case .previewUpload: [
            .heading("Preview"),
            .text("**Preview Changes** runs rsync in dry-run mode: it lists what would change and uploads nothing. The preview shows each change with its action and size. Search paths and filter by action to check them."),
            .text("The size is the total size of the changed files. rsync usually sends less, because it transfers only the parts that changed."),
            .heading("Upload"),
            .steps([
                "Select **Upload Now…** or **Preview Changes**. Both start with a preview.",
                "Review the changes, then select **Upload**.",
                "ArrrSync checks the server folder again and runs a fresh dry run. If the plan changed since you reviewed it, ArrrSync shows the new preview and asks again.",
            ]),
            .text("**Upload All (Copy Mode)…** in the menu bar previews every verified job. Each upload still needs your approval."),
            .heading("Watch a run"),
            .text("Select **View Log** next to the progress, or **View Live Log** in the menu bar. The log shows each step, the exact rsync command, every change, rsync’s progress and summary, and any warnings. It stays in memory until the next run starts and is never saved to disk."),
            .heading("Cancel"),
            .text("**Cancel** stops the run. Files that finished uploading stay on the server. Preview again before you retry."),
            .heading("Activity"),
            .text("**Captain’s Log** in the main window shows a job’s recent runs, and **Activity** shows all of them. Select a run and **Copy Diagnostics** to copy its details. Settings → **Keep activity** sets how many days of history are kept."),
            .related([.whatUploads, .automation, .troubleshooting]),
        ]

        case .automation: [
            .text("Automatic uploads work like a manual upload you’ve already approved: each one runs a fresh dry run first and uploads only if it succeeds. They never delete anything on the server."),
            .heading("Turn them on"),
            .steps([
                "Test the job’s connection. Automatic uploads need a verified job.",
                "Edit the job and choose a **Schedule**.",
                "Turn on **Enable automatic uploads**, then select **Save**.",
            ]),
            .heading("Schedules"),
            .bullets([
                "**On local changes**: ArrrSync watches the folder. After a change, it waits until 5 seconds pass without another change, and at most 60 seconds after the first one, then uploads. It also checks the whole folder when automation starts and when your Mac wakes.",
                "**Every N minutes**: ArrrSync uploads N minutes after the job’s last upload.",
            ]),
            .heading("Pause"),
            .text("**Pause Automatic Uploads** in the menu bar stops new automatic uploads for every job. A run that already started finishes. Manual uploads still work."),
            .heading("When something goes wrong"),
            .bullets([
                "**Network problems** are retried after 30 seconds, 2 minutes and 5 minutes. After that, ArrrSync waits for the next change or interval. When your Mac joins another network or a VPN connects, it tries again about 10 seconds later.",
                "**A locked SSH agent**, such as 1Password, puts the job on hold until you approve. See **1Password SSH Agent**.",
                "**Anything else**, such as a failed sign-in, a changed host key, a replaced server folder or a file type conflict, turns the job’s automatic uploads off. The job shows **Attention** or **Failed**. Fix the cause, then edit the job and turn automatic uploads on again. Host key and sign-in problems also need **Test Connection**.",
                "If ArrrSync quits during a run, the run is marked **Interrupted** and that job’s automatic uploads are turned off.",
            ]),
            .heading("Keep ArrrSync running"),
            .text("Automatic uploads run only while ArrrSync is open. Closing the main window keeps it running in the menu bar; quitting stops it. Turn on **Launch at login** in Settings. Uploads don’t run while your Mac is asleep."),
            .action("Open Settings", .settings),
            .related([.notifications, .onePassword, .menuBar]),
        ]

        case .notifications: [
            .text("ArrrSync can tell you when an upload fails, and asks you when an automatic upload needs your SSH agent approved."),
            .steps([
                "Open Settings and turn on **Notify on upload failures**.",
                "When macOS asks, select **Allow**.",
                "To keep ArrrSync’s notifications on screen until you dismiss them, select **Notification Settings…** and set the style to **Alerts**.",
            ]),
            .action("Open Settings", .settings),
            .action("Open Notification Settings", .notifications),
            .bullets([
                "Each job notifies once per problem, so a repeating failure doesn’t send the same notification again.",
                "Approval requests come with an **Upload Now** button and are sent whenever macOS lets ArrrSync show notifications. Clicking a notification opens the job.",
                "New installs use the Alerts style. If you updated from an earlier version, macOS keeps the style you had.",
                "If you selected **Don’t Allow**, turn notifications on for ArrrSync in System Settings → Notifications.",
            ]),
            .related([.automation, .onePassword]),
        ]

        case .menuBar: [
            .text("ArrrSync keeps an icon in the menu bar while it’s open:"),
            .bullets([
                "A sailboat rocking on a wave: a preview or upload is running.",
                "A sailboat at rest: nothing is running.",
                "A pause symbol: automatic uploads are paused.",
                "A warning triangle: the last run needs attention or failed.",
            ]),
            .text("The menu lists each job and its status, with **Preview Changes**, **Upload Now…** and **Open Job**. It also has **Upload All**, **Pause Automatic Uploads**, the main window, Activity, the log, Settings, this help, and **Quit**."),
            .heading("Menu bar only"),
            .text("Turn on **Show in menu bar only** in Settings to hide ArrrSync from the Dock and the app switcher. ArrrSync then starts with only its menu bar icon. Choose **Show Main Window** or **ArrrSync Help…** from the icon’s menu to open those windows."),
            .text("If the icon is hidden behind the camera notch or other icons, open ArrrSync again from Finder or Spotlight. It shows the main window."),
            .action("Open Settings", .settings),
            .related([.automation, .notifications]),
        ]

        case .permissions: [
            .text("macOS asks before ArrrSync can use some of your data. Allow these when asked. If you denied one, macOS won’t ask again, so change it in System Settings."),
            .bullets([
                "**Folders**: when you choose a folder in Desktop, Documents, Downloads, iCloud Drive, or an external or network volume, macOS may ask. Allow it.",
                "**Data from other apps**: needed for the 1Password SSH agent. If you denied it, turn ArrrSync on in Full Disk Access.",
                "**Full Disk Access**: fixes “macOS blocked access” for folders and the 1Password agent when you denied a prompt earlier. Apps can’t grant this to themselves.",
                "**Local Network**: needed for servers on your local network.",
                "**Notifications**: needed for failure notifications and approval requests.",
                "**Login Items**: if **Launch at login** shows **Approve in Login Items…**, select it and turn ArrrSync on.",
            ]),
            .action("Open Full Disk Access Settings", .fullDiskAccess),
            .action("Open Local Network Settings", .localNetwork),
            .action("Open Notification Settings", .notifications),
            .action("Open Login Items Settings", .loginItems),
            .related([.onePassword, .troubleshooting]),
        ]

        case .troubleshooting: [
            .text("Find the message ArrrSync showed. Messages appear under **Test Connection**, in the job’s **Captain’s Log** and in **Activity**. The log has more detail for the last run."),
            .heading("“Install current rsync” or “A compatible upstream rsync 3.x is required”"),
            .text("This Mac or the server doesn’t have rsync 3.x. See **Install rsync**."),
            .heading("“Install upstream rsync 3.x on the server’s SSH command path”"),
            .text("rsync isn’t installed on the server, or commands that run over SSH can’t find it. See **Install rsync**."),
            .heading("“This Mac doesn’t recognize the server’s host key yet”"),
            .text("Select **Review Server Key…** and compare the fingerprint. See **Server Host Keys**."),
            .heading("“Host key verification failed”"),
            .text("The server’s key changed. Don’t connect until you confirm the new key with the server’s administrator. See **Server Host Keys**."),
            .heading("“SSH authentication failed”"),
            .text("The server didn’t accept your key. Check the username, that the public key is in `~/.ssh/authorized_keys` on the server, and that your agent is unlocked. Try the same connection in Terminal; `-v` shows which keys ssh offers:"),
            .code("ssh -v mysite true"),
            .heading("“The SSH agent is locked or didn’t approve ArrrSync’s request”"),
            .text("Unlock 1Password or your agent, then upload again and approve the request. See **1Password SSH Agent**."),
            .heading("“The server rejected the connection after too many keys were offered”"),
            .text("Tell ssh which key to use with `IdentityFile` and `IdentitiesOnly yes`. See **Other SSH Agents**."),
            .heading("“The SSH agent has no keys” or “couldn’t connect to the SSH agent”"),
            .text("Unlock the agent and check it holds your key. For 1Password, check the key is in a vault the agent uses. If macOS blocked access, turn ArrrSync on in Full Disk Access."),
            .heading("“Couldn’t find the server”"),
            .text("Check the spelling of the host name or SSH alias. If the server is only reachable over a VPN, connect to the VPN first."),
            .heading("“Connection timed out” or “Connection interrupted”"),
            .text("Check your network, VPN and firewall, and that the port is right. Automatic uploads retry network problems three times, and again when your Mac’s network changes, such as when a VPN connects."),
            .heading("“The server directory must exist and allow reading, writing and traversal”"),
            .text("Create the folder on the server, or fix its permissions so your account can write to it. See **Server Folder**."),
            .heading("“Use the physical server directory”"),
            .text("The path is your home folder itself or goes through a symlink. Run `pwd -P` in the folder on the server and use that path."),
            .heading("“Directory identity requires a GNU/Linux or macOS server”"),
            .text("ArrrSync supports servers running GNU/Linux or macOS."),
            .heading("“Unexpected server identity response”"),
            .text("The server’s shell startup files print text. See **Server Folder**."),
            .heading("“The endpoint, directory identity or rsync version changed”"),
            .text("The server folder was replaced, or rsync was updated. Edit the job, check the path, and select **Test Connection**."),
            .heading("“This destination overlaps the job …”"),
            .text("Another job uploads to the same server folder, or one inside it. Choose a separate folder."),
            .heading("“File type conflict”"),
            .text("A server path is a different kind of item than the local one, for example a symlink where a file would go. Rename or remove it on the server, then preview again."),
            .heading("“macOS blocked access”"),
            .text("You denied a macOS prompt earlier. Select **Open Privacy Settings** and turn ArrrSync on in Full Disk Access. See **macOS Permissions**."),
            .heading("“The source folder or volume changed”"),
            .text("The local folder was moved or replaced, or its drive isn’t connected. Connect the drive, or edit the job and choose the folder again."),
            .heading("“Partial transfer”"),
            .text("Some files couldn’t be read or changed, often because they changed during the upload. Preview again. Files that finished uploading stay on the server."),
            .heading("“Destination is out of space”"),
            .text("Free space on the server, then preview again."),
            .heading("“Access denied”"),
            .text("A file or folder on your Mac or the server doesn’t let you read or write it. Check the permissions of the files named in the log."),
            .heading("“Cannot read the job library”"),
            .steps([
                "Quit ArrrSync and keep a copy of `~/Library/Application Support/ArrrSync/library.json`.",
                "Check the previous copy in `library.previous.json` in the same folder.",
                "Set `\"paused\"` to `true` in a copy that looks right, and save it as `library.json`.",
                "Open ArrrSync and review the jobs before you resume automatic uploads.",
            ]),
            .related([.rsync, .connection, .hostKeys, .permissions]),
        ]

        case .privacy: [
            .text("ArrrSync works only between your Mac and your servers. It has no accounts, no servers of its own and no analytics."),
            .heading("What ArrrSync stores"),
            .bullets([
                "Jobs, settings and activity history in `~/Library/Application Support/ArrrSync/library.json`, with the previous version in `library.previous.json`.",
                "Server keys you trust in `known_hosts` in the same folder.",
                "No passwords, private keys or SSH agent data. Your keys stay in your SSH agent or key files.",
                "The live log is kept in memory only and is cleared when the next run starts.",
            ]),
            .text("ArrrSync never changes `~/.ssh` or your SSH configuration."),
            .heading("Safety"),
            .bullets([
                "Every upload, manual or automatic, starts with a fresh dry run.",
                "ArrrSync never deletes files on the server.",
                "It checks the server folder’s identity before each upload, and stops if the folder was replaced.",
                "It blocks uploads that would replace a server item with a different kind of item.",
                "Only network problems are retried automatically, a few times and when the network changes. Each retry starts with a new dry run.",
            ]),
            .related([.whatUploads, .hostKeys]),
        ]
        }
    }
}
