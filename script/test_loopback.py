#!/usr/bin/env python3
"""Run the XCTest bundle against an ephemeral localhost sshd with private trust files."""
import getpass
import os
import pathlib
import shutil
import socket
import subprocess
import tempfile
import time

project = pathlib.Path(__file__).resolve().parents[1]
bundle = project / ".build/Build/Products/Debug/ArrrSyncTests.xctest"
engine = shutil.which("rsync", path="/opt/homebrew/bin:/usr/local/bin")
if not engine or not bundle.exists():
    raise SystemExit("Build the test bundle and install upstream rsync first.")
with tempfile.TemporaryDirectory(prefix="ArrrSync-SSH-") as directory:
    root = pathlib.Path(directory).resolve()
    for key in ("host", "client"):
        subprocess.run(["/usr/bin/ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", root / key], check=True)
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    host_key = (root / "host.pub").read_text().split()[:2]
    (root / "known_hosts").write_text(f"[127.0.0.1]:{port} " + " ".join(host_key) + "\n")
    server = root / "sshd_config"
    server.write_text(f"""ListenAddress 127.0.0.1
Port {port}
HostKey "{root}/host"
PidFile "{root}/pid"
AuthorizedKeysFile "{root}/client.pub"
AllowUsers {getpass.getuser()}
AuthenticationMethods publickey
PasswordAuthentication no
KbdInteractiveAuthentication no
UsePAM no
DisableForwarding yes
PermitTTY no
PermitUserEnvironment no
ForceCommand PATH={pathlib.Path(engine).parent}:/usr/bin:/bin /bin/sh -c "$SSH_ORIGINAL_COMMAND"
""")
    client = root / "config"
    client.write_text(f"""Host arrrsync-fixture
  HostName 127.0.0.1
  Port {port}
  User {getpass.getuser()}
  IdentityFile "{root}/client"
  IdentitiesOnly yes
  IdentityAgent none
  UserKnownHostsFile "{root}/known_hosts"
  GlobalKnownHostsFile /dev/null
  StrictHostKeyChecking yes
  BatchMode yes
""")
    with (root / "server.log").open("w+") as log:
        daemon = subprocess.Popen(["/usr/sbin/sshd", "-D", "-e", "-f", server], stderr=log)
        try:
            for _ in range(50):
                if daemon.poll() is not None:
                    raise RuntimeError("Disposable sshd failed to start.")
                try:
                    with socket.create_connection(("127.0.0.1", port), .2):
                        break
                except OSError:
                    time.sleep(.1)
            ssh = ["/usr/bin/ssh", "-F", client, "arrrsync-fixture", "true"]
            subprocess.run(ssh, check=True, timeout=15)
            for invalid in ("", " ".join((root / "client.pub").read_text().split()[:2])):
                trust = root / "invalid_hosts"
                trust.write_text(f"[127.0.0.1]:{port} {invalid}\n" if invalid else "")
                before = trust.read_bytes()
                result = subprocess.run(ssh[:1] + ["-o", f"UserKnownHostsFile={trust}"] + ssh[1:], capture_output=True)
                assert result.returncode and b"Host key verification failed" in result.stderr and trust.read_bytes() == before
            subprocess.run(["xcrun", "xctest", "-XCTest", "EngineIntegrationTests/testDisposableOpenSSH", bundle],
                           env={**os.environ, "ARRRSYNC_FIXTURE_CONFIG": str(client)}, check=True)
            # Force an agent-only run, including a space in the socket name.
            agent_socket = root / "a b.sock"
            agent = subprocess.Popen(["/usr/bin/ssh-agent", "-D", "-a", agent_socket], stdout=subprocess.DEVNULL)
            try:
                for _ in range(50):
                    if agent_socket.exists():
                        break
                    time.sleep(.05)
                agent_env = {**os.environ, "SSH_AUTH_SOCK": str(agent_socket)}
                subprocess.run(["/usr/bin/ssh-add", root / "client"], env=agent_env, check=True, capture_output=True)
                (root / "client").unlink()
                client.write_text(client.read_text().replace('/client"', '/client.pub"'))
                subprocess.run(["xcrun", "xctest", "-XCTest", "EngineIntegrationTests/testDisposableOpenSSH", bundle],
                               env={**os.environ, "ARRRSYNC_FIXTURE_CONFIG": str(client), "ARRRSYNC_FIXTURE_SOCKET": str(agent_socket)}, check=True)
            finally:
                agent.terminate()
                agent.wait(timeout=5)
        except Exception:
            log.seek(0)
            print(log.read()[-2500:])
            raise
        finally:
            if daemon.poll() is None:
                daemon.terminate()
            daemon.wait(timeout=5)
