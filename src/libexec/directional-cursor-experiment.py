"""Prepare or undo the directional cursor for the user's next Niri login."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import socket
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
RECIPE = ROOT / "compositors/niri/build-directional-niri"
PATCH = ROOT / "compositors/niri/directional-cursor.patch"
DROP_IN = ROOT / "compositors/niri/60-tonantzintla.conf"
SUPPORTED_VERSION = "26.04"


def xdg(name, default):
    path = Path(os.environ.get(name, ""))
    return path if path.is_absolute() else Path.home() / default


def executable(path):
    return path.is_file() and os.access(path, os.X_OK)


def atomic_write(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temporary:
        staged = Path(temporary.name)
        try:
            temporary.write(content)
            temporary.close()
            os.replace(staged, path)
        finally:
            staged.unlink(missing_ok=True)


def systemctl(*arguments):
    try:
        result = subprocess.run(
            ["systemctl", "--user", *arguments], capture_output=True, text=True, timeout=8,
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        raise ValueError("Could not reach your systemd user session.") from error
    if result.returncode:
        raise ValueError("Could not update or check your Niri user service.")
    return result.stdout


class Experiment:
    def __init__(self, config_home, data_home, home):
        runtime = data_home / "tonantzintla"
        self.launcher = runtime / "bin/niri-tonantzintla"
        self.legacy = runtime / ".tonantzintla-install/niri-tonantzintla"
        self.preference = config_home / "tonantzintla/directional-cursor"
        self.drop_in = config_home / "systemd/user/niri.service.d/60-tonantzintla.conf"
        self.link = home / ".local/bin/niri-tonantzintla"
        self.artifact = data_home / "tonantzintla-experiments/niri-tonantzintla"
        self.lock = self.artifact.with_name("directional-cursor.lock")
        self.stamp = self.artifact.with_name("directional-cursor.hash")
        self.log = self.artifact.with_name("directional-cursor-build.log")
        self.drop_in_content = DROP_IN.read_bytes()

    def owns_drop_in(self):
        return (not self.drop_in.is_symlink() and self.drop_in.is_file()
                and self.drop_in.read_bytes() == self.drop_in_content)

    def owns_launcher(self):
        return self.link.is_symlink() and self.link.readlink() == self.launcher

    def live_niri(self):
        endpoint = os.environ.get("NIRI_SOCKET")
        if not endpoint:
            raise ValueError("This experiment is available in a supported Niri session.")
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as peer:
                peer.settimeout(2)
                peer.connect(endpoint)
                pid, _, _ = struct.unpack("3i", peer.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12))
                with peer.makefile("rb") as lines:
                    peer.sendall(b'"Version"\n')
                    version = json.loads(lines.readline()).get("Ok", {}).get("Version")
                    peer.sendall(b'{"DirectionalCursor":{}}\n')
                    enabled = json.loads(lines.readline()).get("Ok", {}).get("DirectionalCursor")
            if not isinstance(version, str):
                raise ValueError("Could not identify the running Niri session.")
            return version, pid, enabled is True
        except (OSError, AttributeError, json.JSONDecodeError) as error:
            raise ValueError("Could not reach the running Niri session.") from error

    def systemd_state(self):
        return dict(
            line.split("=", 1) for line in systemctl(
                "show", "niri.service", "--property=LoadState,MainPID,ExecStart,DropInPaths"
            ).splitlines() if "=" in line
        )

    def stock_version(self):
        check = subprocess.run(
            ["/usr/bin/niri", "--version"], capture_output=True, text=True, timeout=8,
        )
        if check.returncode == 0 and check.stdout.startswith("niri "):
            return check.stdout.strip().removeprefix("niri ").partition(" ")[0]
        raise ValueError("Could not identify the system Niri package.")

    def reload_systemd(self):
        systemctl("daemon-reload")

    def inspect(self):
        owns_drop_in = self.owns_drop_in()
        owns_launcher = self.owns_launcher()
        requested = owns_drop_in or owns_launcher
        state = dict(supported=False, requested=requested, prepared=False, active=False, message="")
        try:
            version, pid, active = self.live_niri()
            state["active"] = active
            service = self.systemd_state()
            exec_start = service.get("ExecStart", "")
            loaded = str(self.drop_in) in service.get("DropInPaths", "") and str(self.link) in exec_start
            if version.partition(" ")[0] != SUPPORTED_VERSION:
                raise ValueError(f"This preview supports Niri {SUPPORTED_VERSION}. Your session reports {version}.")
            stock = self.stock_version()
            if stock != SUPPORTED_VERSION:
                raise ValueError(f"This preview supports Niri {SUPPORTED_VERSION}. Your system package reports {stock}.")
            if service.get("LoadState") != "loaded" or service.get("MainPID") != str(pid):
                raise ValueError("The running Niri session must be started by the niri.service user unit.")
            for path, owned in [(self.link, owns_launcher), (self.drop_in, owns_drop_in)]:
                if os.path.lexists(path) and not owned:
                    raise ValueError(f"A custom file already exists at {path}.")
            if not loaded and not re.search(r"argv\[\]=(?:/usr/bin/)?niri --session ;", exec_start):
                raise ValueError("Your Niri service has a custom launch command.")
            if owns_drop_in and not loaded:
                raise ValueError("The user service did not load Tonantzintla’s login override.")
            if owns_drop_in and self.preference.is_file() and self.preference.read_bytes().strip() == b"off":
                raise ValueError("The earlier preparation has rotation turned off. Undo it before preparing again.")
            state["prepared"] = owns_drop_in and owns_launcher and loaded and (
                executable(self.artifact) or executable(self.legacy)
            )
            state["supported"] = True
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            state["message"] = str(error)
        return state

    def ensure_build(self):
        fingerprint = hashlib.sha256(RECIPE.read_bytes() + PATCH.read_bytes()).hexdigest()
        if executable(self.artifact) and self.stamp.is_file() and self.stamp.read_text() == fingerprint:
            return
        with tempfile.TemporaryDirectory(dir=self.artifact.parent) as directory:
            output = Path(directory) / "niri"
            if executable(self.legacy) and not self.stamp.exists():
                shutil.copy2(self.legacy, output)
            else:
                env = dict(os.environ)
                env.setdefault("CARGO_BUILD_JOBS", "4")
                env["GIT_TERMINAL_PROMPT"] = "0"
                with self.log.open("w") as log:
                    result = subprocess.run(
                        [RECIPE, output], env=env, stdin=subprocess.DEVNULL,
                        stdout=log, stderr=subprocess.STDOUT,
                    )
                if result.returncode:
                    raise ValueError(f"The Niri build failed. Build log: {self.log}")
            if not executable(output):
                raise ValueError("The Niri build did not produce an executable.")
            check = subprocess.run([output, "--version"], capture_output=True, text=True, timeout=8)
            if check.returncode or not check.stdout.startswith(f"niri {SUPPORTED_VERSION} "):
                raise ValueError("The prepared Niri build did not start or did not match the supported version.")
            os.replace(output, self.artifact)
            atomic_write(self.stamp, fingerprint.encode())

    def change(self, enabled):
        self.artifact.parent.mkdir(parents=True, exist_ok=True)
        with self.lock.open("a") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError as error:
                raise ValueError("Directional cursor is already being prepared in another window.") from error
            return self.apply(enabled)

    def apply(self, enabled):
        if enabled:
            state = self.inspect()
            if not state["supported"]:
                raise ValueError(state["message"])
            self.ensure_build()
            state = self.inspect()
            if not state["supported"]:
                raise ValueError(state["message"])

        had_link = self.owns_launcher()
        had_drop_in = self.owns_drop_in()
        old_preference = None
        if enabled and os.path.lexists(self.preference):
            if self.preference.is_symlink() or not self.preference.is_file():
                raise ValueError(f"The cursor preference is managed elsewhere: {self.preference}")
            old_preference = self.preference.read_bytes()
            if old_preference.strip() not in (b"on", b"off"):
                raise ValueError(f"The cursor preference has an unknown format: {self.preference}")

        preference_written = False
        try:
            if enabled:
                if not executable(self.launcher):
                    raise ValueError("The Tonantzintla Niri launcher is unavailable.")
                if not had_link:
                    self.link.parent.mkdir(parents=True, exist_ok=True)
                    self.link.symlink_to(self.launcher)
                atomic_write(self.preference, b"on\n")
                preference_written = True
                if not had_drop_in:
                    atomic_write(self.drop_in, self.drop_in_content)
            else:
                if had_drop_in:
                    self.drop_in.unlink()
                if had_link:
                    self.link.unlink()
            self.reload_systemd()
            state = self.inspect()
            if enabled and not state["prepared"]:
                raise ValueError("Niri’s next login could not be verified.")
            return state
        except (OSError, ValueError, subprocess.SubprocessError):
            if enabled:
                if not had_drop_in and self.owns_drop_in():
                    self.drop_in.unlink()
                if not had_link and self.owns_launcher():
                    self.link.unlink()
                if preference_written:
                    if old_preference is None:
                        self.preference.unlink(missing_ok=True)
                    else:
                        atomic_write(self.preference, old_preference)
            else:
                if had_drop_in:
                    atomic_write(self.drop_in, self.drop_in_content)
                if had_link and not os.path.lexists(self.link):
                    self.link.symlink_to(self.launcher)
            try:
                self.reload_systemd()
            except (OSError, ValueError):
                pass
            raise


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("status", "enable", "disable"))
    args = parser.parse_args()
    try:
        experiment = Experiment(xdg("XDG_CONFIG_HOME", ".config"), xdg("XDG_DATA_HOME", ".local/share"), Path.home())
        result = experiment.inspect() if args.action == "status" else experiment.change(args.action == "enable")
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        result = {"error": str(error)}
    print(json.dumps(result))


if __name__ == "__main__":
    main()
