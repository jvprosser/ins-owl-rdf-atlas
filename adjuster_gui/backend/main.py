"""Process entrypoint. `python adjuster_gui/backend/main.py` (CML Application command).

Binds CDSW_APP_PORT when running as a Cloudera AI Application; 8010 locally.

Cloudera AI Applications execute this script inside a notebook/IPython kernel. Rather
than starting uvicorn in that kernel (asyncio/event-loop conflicts), we spawn uvicorn
as a **child process** with ``subprocess.Popen`` — the same pattern as the Process
Mapper (AgentBPM).

Re-running the entrypoint replaces the uvicorn child. A previous Application
engine can exit and leave that child listening, still serving the old code.
"""

from __future__ import annotations

import os
import re
import signal
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request

# Resolve the backend dir robustly. In a pasted notebook cell __file__ is undefined,
# so fall back to the CDSW project layout / cwd. Override with BACKEND_DIR if needed.
try:
    _BACKEND_DIR = os.path.dirname(os.path.abspath(__file__))
except NameError:
    _cwd = os.getcwd()
    _candidates = [
        _cwd if os.path.basename(_cwd) == "backend" else "",
        os.path.join(_cwd, "adjuster_gui", "backend"),
        os.path.join(_cwd, "backend"),
    ]
    _BACKEND_DIR = next(
        (
            path
            for path in _candidates
            if path and os.path.isfile(os.path.join(path, "main.py"))
        ),
        os.path.join(_cwd, "adjuster_gui", "backend"),
    )
BACKEND_DIR = os.environ.get("BACKEND_DIR", _BACKEND_DIR)

if BACKEND_DIR not in sys.path:
    sys.path.insert(0, BACKEND_DIR)

from app import main as app_main  # noqa: E402

_SHUTDOWN_TIMEOUT_S = 30.0
_PORT_FREE_TIMEOUT_S = 20.0
_STARTUP_TIMEOUT_S = 15.0


def _probe_host(host: str) -> str:
    return "127.0.0.1" if host in ("", "0.0.0.0") else host


def _health_ok(host: str, port: int) -> bool:
    url = f"http://{_probe_host(host)}:{port}/health"
    try:
        with urllib.request.urlopen(url, timeout=2) as resp:
            return resp.status == 200
    except (urllib.error.URLError, TimeoutError, OSError):
        return False


def _port_in_use(host: str, port: int) -> bool:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.settimeout(0.25)
        return sock.connect_ex((_probe_host(host), port)) == 0


def _wait_port_free(host: str, port: int, timeout: float) -> bool:
    deadline = time.time() + timeout
    while time.time() < deadline:
        if not _port_in_use(host, port):
            return True
        time.sleep(0.25)
    return False


def _command(pid: int) -> str:
    try:
        return subprocess.check_output(
            ["ps", "-p", str(pid), "-o", "command="],
            text=True,
            stderr=subprocess.DEVNULL,
        )
    except (OSError, subprocess.CalledProcessError):
        return ""


def _listener_pids(port: int) -> list[int]:
    attempts = (
        ["lsof", "-nP", "-t", f"-iTCP:{port}", "-sTCP:LISTEN"],
        ["fuser", "-n", "tcp", str(port)],
    )
    pids: list[int] = []
    for cmd in attempts:
        try:
            out = subprocess.check_output(cmd, text=True, stderr=subprocess.STDOUT)
        except (OSError, subprocess.CalledProcessError):
            continue
        for token in out.replace("\n", " ").split():
            if token.isdigit():
                pids.append(int(token))
        if pids:
            return pids
    try:
        out = subprocess.check_output(
            ["ss", "-ltnp", f"sport = :{port}"],
            text=True,
            stderr=subprocess.DEVNULL,
        )
    except (OSError, subprocess.CalledProcessError):
        return []
    return [int(pid) for pid in re.findall(r"pid=(\d+)", out)]


def _stop_existing() -> None:
    """Stop a uvicorn subprocess started by a previous run in this kernel."""
    proc = app_main._server_proc
    if proc is not None and proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=_SHUTDOWN_TIMEOUT_S)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=5)
    app_main._server_proc = None


def _stop_orphan_server() -> None:
    """Stop a leftover uvicorn from an earlier Application engine."""
    host = app_main.APP_HOST
    port = app_main.APP_PORT
    if not _port_in_use(host, port):
        return
    if not _health_ok(host, port):
        raise RuntimeError(
            f"Port {port} is in use but is not our /health endpoint. "
            "Restart the CML kernel or free the port before starting."
        )
    pids = [pid for pid in _listener_pids(port) if "app.main:app" in _command(pid)]
    if not pids:
        raise RuntimeError(
            f"Port {port} is serving Claims Copilot, but this process cannot replace it. "
            "Stop the Application in Cloudera AI, then start it again."
        )
    for pid in pids:
        os.kill(pid, signal.SIGTERM)
    if _wait_port_free(host, port, _PORT_FREE_TIMEOUT_S):
        return
    for pid in pids:
        try:
            os.kill(pid, signal.SIGKILL)
        except OSError:
            pass
    if not _wait_port_free(host, port, 5):
        raise RuntimeError(
            f"Port {port} is still in use after shutdown. "
            "Stop the Application in Cloudera AI, then start it again."
        )


def _uvicorn_cmd() -> list[str]:
    return [
        sys.executable,
        "-m",
        "uvicorn",
        "app.main:app",
        "--host",
        app_main.APP_HOST,
        "--port",
        str(app_main.APP_PORT),
        "--log-level",
        "info",
    ]


def run() -> None:
    """Spawn uvicorn in a subprocess and block until it exits."""

    def _stop_on_signal(signum: int, _frame: object) -> None:
        _stop_existing()
        raise SystemExit(128 + signum)

    signal.signal(signal.SIGTERM, _stop_on_signal)
    signal.signal(signal.SIGINT, _stop_on_signal)

    # A re-run in the same kernel keeps the already-imported APP_HOST. On CML
    # that must be loopback even if an older import captured 0.0.0.0.
    if os.environ.get("CDSW_APP_PORT") and not os.environ.get("APP_HOST"):
        app_main.APP_HOST = "127.0.0.1"

    _stop_existing()
    _stop_orphan_server()

    proc = subprocess.Popen(
        _uvicorn_cmd(),
        cwd=BACKEND_DIR,
        env=os.environ.copy(),
    )
    app_main._server_proc = proc

    deadline = time.time() + _STARTUP_TIMEOUT_S
    while time.time() < deadline:
        code = proc.poll()
        if code is not None:
            raise RuntimeError(
                f"Uvicorn exited during startup (code {code}). "
                "Check stderr above for bind errors (e.g. address already in use)."
            )
        if _health_ok(app_main.APP_HOST, app_main.APP_PORT):
            print(f"Claims Copilot serving on port {app_main.APP_PORT} (pid {proc.pid})")
            break
        time.sleep(0.2)
    else:
        _stop_existing()
        raise RuntimeError(
            f"Uvicorn started (pid {proc.pid}) but /health did not respond "
            f"within {_STARTUP_TIMEOUT_S:.0f}s on port {app_main.APP_PORT}."
        )

    try:
        proc.wait()
    except KeyboardInterrupt:
        _stop_existing()


if __name__ == "__main__":
    run()
