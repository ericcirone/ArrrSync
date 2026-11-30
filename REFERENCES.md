# Technical references

- DropSync inspiration: https://www.mudflatsoftware.com/ — original product reference, not a mandate to clone.
- rsync upstream manual: https://www.samba.org/ftp/rsync/rsync.html — dry runs, itemized output, protected/secluded arguments, exclude behavior, deletion limits and exit semantics. Verify against installed engine versions.
- rsync upstream downloads/news: https://rsync.samba.org/ — select a maintained patched version and review its license before redistribution.
- OpenSSH client manual: https://man.openbsd.org/ssh — command behavior and configuration.
- OpenSSH config: https://man.openbsd.org/ssh_config — BatchMode, IdentityAgent, host key checking, ProxyJump, timeout options.
- 1Password SSH agent: https://developer.1password.com/docs/ssh/agent/ — provider setup and user approval; verify actual socket and behavior on target Mac.
- Apple SMAppService: https://developer.apple.com/documentation/servicemanagement/smappservice — launch at login.
- Apple FSEvents: https://developer.apple.com/documentation/coreservices/file_system_events — filesystem event monitoring.
- Foundation Process: https://developer.apple.com/documentation/foundation/process — subprocess orchestration.

These references are implementation guidance. Recheck installed tool capabilities and current platform behavior as part of development. No proprietary assets or source code are included.
