"""Network helpers for Talaria Control (LAN IP, Hotspot, firewall hints)."""

from __future__ import annotations

import json
import os
import re
import socket
import subprocess
import sys
import time
from pathlib import Path
from typing import Any


DEFAULT_PORT = 8069
HTTPS_PORT = 8443
STATE_CANDIDATES = [
    Path(os.environ.get("TALARIA_HOME", r"C:\Talaria")) / "talaria_state.json",
    Path.home() / "Talaria" / "talaria_state.json",
]


def load_state() -> dict[str, Any]:
    for path in STATE_CANDIDATES:
        if path.is_file():
            try:
                return json.loads(path.read_text(encoding="utf-8"))
            except (OSError, json.JSONDecodeError):
                continue
    env_state = os.environ.get("TALARIA_STATE")
    if env_state and Path(env_state).is_file():
        return json.loads(Path(env_state).read_text(encoding="utf-8"))
    # Repo / docker layout next to control/
    docker_dir = _discover_compose_dir()
    return {
        "http_port": DEFAULT_PORT,
        "https_port": HTTPS_PORT,
        "talaria_home": str(Path(os.environ.get("TALARIA_HOME", r"C:\Talaria"))),
        "backend": "docker" if docker_dir else "service",
        "compose_dir": str(docker_dir) if docker_dir else "",
    }


def _discover_compose_dir() -> Path | None:
    env = os.environ.get("TALARIA_COMPOSE_DIR")
    if env and (Path(env) / "docker-compose.yml").is_file():
        return Path(env).resolve()
    here = Path(__file__).resolve().parent
    candidates = [
        here.parent.parent / "docker",  # repo/windows/control -> repo/docker
        here.parent / "docker",
        Path.cwd() / "docker",
        Path.cwd(),
    ]
    for c in candidates:
        if (c / "docker-compose.yml").is_file():
            return c.resolve()
    return None


def compose_dir() -> Path | None:
    st = load_state()
    raw = st.get("compose_dir") or ""
    if raw and (Path(raw) / "docker-compose.yml").is_file():
        return Path(raw)
    return _discover_compose_dir()


def use_docker_backend() -> bool:
    st = load_state()
    if str(st.get("backend") or "").lower() == "docker":
        return compose_dir() is not None
    if str(st.get("backend") or "").lower() == "service":
        return False
    return compose_dir() is not None


def _subprocess_text_kwargs() -> dict:
    # Windows console often emits OEM/UTF-8 bytes that break default cp1251 text mode.
    return {
        "capture_output": True,
        "text": True,
        "encoding": "utf-8",
        "errors": "replace",
    }


def _compose_cmd(compose: Path, *args: str, timeout: int = 180) -> subprocess.CompletedProcess[str]:
    cmd = ["docker", "compose", "-f", str(compose / "docker-compose.yml"), *args]
    kwargs: dict = {
        **_subprocess_text_kwargs(),
        "timeout": timeout,
        "cwd": str(compose),
    }
    if is_windows():
        kwargs["creationflags"] = getattr(subprocess, "CREATE_NO_WINDOW", 0)
    return subprocess.run(cmd, **kwargs)


def talaria_home() -> Path:
    st = load_state()
    return Path(st.get("talaria_home") or os.environ.get("TALARIA_HOME", r"C:\Talaria"))


def https_port() -> int:
    return int(load_state().get("https_port") or HTTPS_PORT)


def app_url(ip: str, port: int | None = None) -> str:
    """QR / phone URL — HTTPS so browsers allow live camera."""
    p = port or https_port()
    return f"https://{ip}:{p}/app/"


def http_app_url(ip: str, port: int | None = None) -> str:
    p = port or int(load_state().get("http_port") or DEFAULT_PORT)
    return f"http://{ip}:{p}/app/"


def is_windows() -> bool:
    return sys.platform.startswith("win")


def resolve_python_exe() -> str:
    """Prefer Windows `py` launcher; fall back to sys.executable / python."""
    if is_windows():
        for name in ("py", "python", "python3"):
            try:
                r = subprocess.run(
                    [name, "-c", "import sys; print(sys.executable)"],
                    **_subprocess_text_kwargs(),
                    timeout=10,
                    creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
                )
                path = (r.stdout or "").strip().splitlines()
                if r.returncode == 0 and path and Path(path[-1]).is_file():
                    return path[-1]
            except (OSError, subprocess.SubprocessError, UnicodeError):
                continue
    exe = Path(sys.executable)
    if exe.is_file():
        return str(exe)
    return sys.executable


def _run(cmd: list[str], timeout: int = 15) -> subprocess.CompletedProcess[str]:
    kwargs: dict = {**_subprocess_text_kwargs(), "timeout": timeout}
    if is_windows():
        kwargs["creationflags"] = getattr(subprocess, "CREATE_NO_WINDOW", 0)
    return subprocess.run(cmd, **kwargs)


def detect_lan_ipv4() -> str | None:
    """Best-effort primary LAN IPv4 (not 127.0.0.1)."""
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.settimeout(0.5)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        if ip and not ip.startswith("127."):
            return ip
    except OSError:
        pass

    if is_windows():
        try:
            out = _run(["ipconfig"]).stdout
            # Prefer Wi-Fi / Ethernet adapter addresses.
            blocks = re.split(r"\r?\n\r?\n", out)
            preferred = []
            other = []
            for block in blocks:
                m = re.search(r"IPv4[^:]*:\s*([0-9.]+)", block)
                if not m:
                    continue
                ip = m.group(1)
                if ip.startswith("127."):
                    continue
                label = block.splitlines()[0].lower() if block.splitlines() else ""
                if "wi-fi" in label or "wireless" in label or "ethernet" in label:
                    preferred.append(ip)
                else:
                    other.append(ip)
            if preferred:
                return preferred[0]
            if other:
                return other[0]
        except (OSError, subprocess.SubprocessError):
            pass
    return None


def detect_hotspot_ipv4() -> str | None:
    """Windows Mobile Hotspot host IP is often 192.168.137.1."""
    if not is_windows():
        return None
    try:
        out = _run(["ipconfig"]).stdout
        # Look for adapter mentioning Hotspot / Local Area Connection* hosted network
        blocks = re.split(r"\r?\n\r?\n", out)
        for block in blocks:
            head = block.splitlines()[0].lower() if block.splitlines() else ""
            if "hotspot" in head or "hosted" in head or "local area connection*" in head:
                m = re.search(r"IPv4[^:]*:\s*([0-9.]+)", block)
                if m:
                    return m.group(1)
        # Common default
        for block in blocks:
            m = re.search(r"IPv4[^:]*:\s*(192\.168\.137\.\d+)", block)
            if m:
                return m.group(1)
    except (OSError, subprocess.SubprocessError):
        pass
    return "192.168.137.1"


def odoo_http_ok(port: int | None = None, timeout: float = 1.5) -> bool:
    p = port or int(load_state().get("http_port") or DEFAULT_PORT)
    try:
        with socket.create_connection(("127.0.0.1", p), timeout=timeout):
            return True
    except OSError:
        return False


def _service_names_matching(*needles: str) -> list[str]:
    """Windows SERVICE_NAME values whose name contains any needle (case-insensitive)."""
    if not is_windows():
        return []
    names: list[str] = []
    try:
        out = _run(["sc", "query", "type=", "service", "state=", "all"]).stdout or ""
    except (OSError, subprocess.SubprocessError, UnicodeError):
        out = ""
    for line in out.splitlines():
        line = line.strip()
        if line.upper().startswith("SERVICE_NAME:"):
            name = line.split(":", 1)[1].strip()
            low = name.lower()
            if any(n in low for n in needles):
                names.append(name)
    # Fallback: Get-Service (catches odd installer names / display-only mismatches)
    if not names:
        try:
            pattern = "|".join(re.escape(n) for n in needles)
            ps = (
                f"Get-Service | Where-Object {{ $_.Name -match '{pattern}' "
                f"-or $_.DisplayName -match '{pattern}' }} | "
                f"ForEach-Object {{ $_.Name }}"
            )
            r = _run(["powershell", "-NoProfile", "-Command", ps], timeout=30)
            for line in (r.stdout or "").splitlines():
                name = line.strip()
                if name and name not in names:
                    names.append(name)
        except (OSError, subprocess.SubprocessError, UnicodeError):
            pass
    # Optional override from talaria_state.json: "odoo_service": "ExactName"
    st = load_state()
    for key in ("odoo_service", "odoo_services"):
        raw = st.get(key)
        if isinstance(raw, str) and raw.strip():
            if raw.strip() not in names:
                names.insert(0, raw.strip())
        elif isinstance(raw, list):
            for item in raw:
                s = str(item).strip()
                if s and s not in names:
                    names.insert(0, s)
    return names


def list_odoo_services() -> list[str]:
    return _service_names_matching("odoo", "openerp")


def list_postgres_services() -> list[str]:
    return _service_names_matching("postgres", "postgresql", "openpg")


def odoo_pid_path() -> Path:
    return talaria_home() / "odoo.pid"


def resolve_odoo_bin() -> tuple[Path | None, Path | None]:
    """Return (python_exe, odoo-bin) from state / common Odoo Windows paths."""
    st = load_state()
    root = Path(st.get("odoo_root") or "")
    conf = Path(st.get("conf_path") or "")
    candidates_root = [root] if root.is_dir() else []
    pf = Path(os.environ.get("ProgramFiles", r"C:\Program Files"))
    try:
        candidates_root.extend(sorted(pf.glob("Odoo 18*"), reverse=True))
    except OSError:
        pass
    for base in candidates_root:
        py = base / "python" / "python.exe"
        bin_path = base / "server" / "odoo-bin"
        if py.is_file() and bin_path.is_file():
            return py, bin_path
        bin_path2 = base / "odoo-bin"
        if py.is_file() and bin_path2.is_file():
            return py, bin_path2
    if conf.is_file():
        # conf alone is not enough without python/odoo-bin
        pass
    return None, None


def start_odoo_process() -> tuple[bool, str]:
    """Start odoo-bin as a background process when no Windows service exists."""
    if odoo_http_ok():
        return True, "Odoo already listening on :8069"
    py, bin_path = resolve_odoo_bin()
    if not py or not bin_path:
        return False, "odoo-bin not found (set odoo_root in C:\\Talaria\\talaria_state.json)"
    st = load_state()
    conf = Path(st.get("conf_path") or "")
    home = talaria_home()
    home.mkdir(parents=True, exist_ok=True)
    log = home / "odoo_control.log"
    cmd = [str(py), str(bin_path)]
    if conf.is_file():
        cmd.extend(["-c", str(conf)])
    try:
        kwargs: dict = {
            "stdout": open(log, "a", encoding="utf-8", errors="replace"),
            "stderr": subprocess.STDOUT,
            "cwd": str(bin_path.parent),
        }
        if is_windows():
            kwargs["creationflags"] = getattr(subprocess, "CREATE_NO_WINDOW", 0)
        proc = subprocess.Popen(cmd, **kwargs)
        odoo_pid_path().write_text(str(proc.pid), encoding="utf-8")
        return True, f"Started odoo-bin (pid {proc.pid})"
    except OSError as exc:
        return False, str(exc)


def stop_odoo_process() -> tuple[bool, str]:
    pid_path = odoo_pid_path()
    stopped = False
    if pid_path.is_file():
        try:
            pid = int(pid_path.read_text(encoding="utf-8").strip())
            _run(["taskkill", "/PID", str(pid), "/T", "/F"])
            stopped = True
        except (OSError, ValueError, subprocess.SubprocessError, UnicodeError):
            pass
        try:
            pid_path.unlink(missing_ok=True)  # type: ignore[call-arg]
        except TypeError:
            if pid_path.exists():
                pid_path.unlink()
        except OSError:
            pass
    # Also kill any odoo-bin still bound via command line
    _run(
        [
            "powershell",
            "-NoProfile",
            "-Command",
            "Get-CimInstance Win32_Process | Where-Object {"
            "  $_.CommandLine -and ($_.CommandLine -like '*odoo-bin*')"
            "} | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }",
        ],
        timeout=30,
    )
    return True, "Stopped odoo-bin" if stopped or not odoo_http_ok() else "odoo-bin stop attempted"


def _https_dirs() -> tuple[Path, Path, Path]:
    """Return (proxy_script, cert_pem, key_pem). Prefer C:\\Talaria\\https."""
    home = talaria_home()
    candidates = [
        home / "https",
        Path(__file__).resolve().parent.parent / "https",
        Path(__file__).resolve().parent / "https",
    ]
    for base in candidates:
        script = base / "https_proxy.py"
        cert = base / "certs" / "cert.pem"
        key = base / "certs" / "key.pem"
        if script.is_file() and cert.is_file() and key.is_file():
            return script, cert, key
    # Fallback layout: repo root https_proxy.py + certs/
    repo = Path(__file__).resolve().parents[2]
    script = repo / "https_proxy.py"
    cert = repo / "certs" / "cert.pem"
    key = repo / "certs" / "key.pem"
    return script, cert, key


def https_proxy_pid_path() -> Path:
    return talaria_home() / "https_proxy.pid"


def https_ok(timeout: float = 1.5) -> bool:
    try:
        with socket.create_connection(("127.0.0.1", https_port()), timeout=timeout):
            return True
    except OSError:
        return False


def stop_https_proxy() -> tuple[bool, str]:
    pid_path = https_proxy_pid_path()
    stopped = False
    if pid_path.is_file():
        try:
            pid = int(pid_path.read_text(encoding="utf-8").strip())
            if is_windows():
                _run(["taskkill", "/PID", str(pid), "/F"])
            else:
                os.kill(pid, 15)
            stopped = True
        except (OSError, ValueError, subprocess.SubprocessError):
            pass
        try:
            pid_path.unlink(missing_ok=True)  # type: ignore[call-arg]
        except TypeError:
            if pid_path.exists():
                pid_path.unlink()
        except OSError:
            pass
    # Best-effort: kill by command line on Windows
    if is_windows():
        _run(
            [
                "powershell",
                "-NoProfile",
                "-Command",
                "Get-CimInstance Win32_Process |"
                " Where-Object {"
                "   ($_.Name -match 'python|py\\.exe') -and"
                "   ($_.CommandLine -like '*https_proxy.py*')"
                " } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }",
            ]
        )
    return True, "HTTPS proxy остановлен" if stopped else "HTTPS proxy не был запущен"


def _tail_log(path: Path, max_chars: int = 400) -> str:
    try:
        if not path.is_file():
            return ""
        data = path.read_text(encoding="utf-8", errors="replace")
        return data[-max_chars:].strip()
    except OSError:
        return ""


def start_https_proxy() -> tuple[bool, str]:
    """Start TLS proxy the same way as a working manual `py https_proxy.py …`."""
    script, cert, key = _https_dirs()
    if not script.is_file():
        return False, f"Не найден https_proxy.py ({script})"
    if not cert.is_file() or not key.is_file():
        return False, f"Нет сертификатов: {cert.parent}"
    if https_ok():
        return True, f"HTTPS already on :{https_port()}"

    stop_https_proxy()
    home = talaria_home()
    home.mkdir(parents=True, exist_ok=True)
    log = home / "https_proxy.log"
    port = https_port()
    args = [
        str(script),
        "--host",
        "0.0.0.0",
        "--port",
        str(port),
        "--cert",
        str(cert),
        "--key",
        str(key),
    ]
    # Same as manual: prefer `py` launcher on Windows (python.exe often missing from PATH).
    launchers: list[list[str]] = []
    if is_windows():
        launchers.append(["py", *args])
    launchers.append([resolve_python_exe(), *args])
    if sys.executable and [sys.executable, *args] not in launchers:
        launchers.append([sys.executable, *args])

    errors: list[str] = []
    env = os.environ.copy()
    env["PYTHONIOENCODING"] = "utf-8"
    env["PYTHONUTF8"] = "1"
    for cmd in launchers:
        try:
            log_fh = open(log, "a", encoding="utf-8", errors="replace")
            kwargs: dict = {
                "stdout": log_fh,
                "stderr": subprocess.STDOUT,
                "cwd": str(script.parent),
                "env": env,
            }
            if is_windows():
                # DETACHED so proxy survives if Control is closed; no console window.
                cf = getattr(subprocess, "CREATE_NO_WINDOW", 0) | getattr(
                    subprocess, "DETACHED_PROCESS", 0
                )
                kwargs["creationflags"] = cf
                kwargs["close_fds"] = False
            proc = subprocess.Popen(cmd, **kwargs)
            https_proxy_pid_path().write_text(str(proc.pid), encoding="utf-8")
            for _ in range(15):
                time.sleep(0.2)
                if https_ok():
                    return True, f"HTTPS :{port} (pid {proc.pid}, via {cmd[0]})"
                if proc.poll() is not None:
                    break
            if proc.poll() is not None:
                errors.append(f"{cmd[0]} exited {proc.returncode}")
            else:
                errors.append(f"{cmd[0]} started pid {proc.pid} but :{port} not listening")
                try:
                    proc.terminate()
                except OSError:
                    pass
        except OSError as exc:
            errors.append(f"{cmd[0]}: {exc}")

    tail = _tail_log(log)
    detail = "; ".join(errors) or "launch failed"
    if tail:
        detail = f"{detail} | log: {tail}"
    return False, detail


def start_odoo() -> tuple[bool, str]:
    """Prefer Docker Compose when docker/ is present; else Windows Odoo service."""
    if use_docker_backend():
        compose = compose_dir()
        assert compose is not None
        ensure_firewall_rules()
        r = _compose_cmd(compose, "up", "-d", timeout=300)
        if r.returncode != 0:
            return False, (r.stderr or r.stdout or "docker compose up failed")[:500]
        return True, f"Docker stack up ({compose})"

    if not is_windows():
        return False, "Without Docker: Start Odoo only on Windows service"

    # Postgres first (Odoo Windows stack)
    for name in list_postgres_services():
        try:
            r = _run(["sc", "start", name])
            blob = f"{r.stdout}\n{r.stderr}".lower()
            if r.returncode != 0 and "already" not in blob and "уже" not in blob:
                _run(["net", "start", name])
        except (OSError, subprocess.SubprocessError, UnicodeError):
            pass

    services = list_odoo_services()
    errors: list[str] = []
    msg = ""
    for name in services:
        try:
            r = _run(["sc", "start", name])
            blob = f"{r.stdout}\n{r.stderr}".lower()
            if r.returncode == 0 or "already running" in blob or "уже запущ" in blob:
                msg = f"Started service {name}"
                break
            errors.append(f"{name}: {r.stderr or r.stdout}")
        except (OSError, subprocess.SubprocessError, UnicodeError) as exc:
            errors.append(str(exc))
    if not msg:
        for name in services:
            try:
                r = _run(["net", "start", name])
                blob = f"{r.stdout}\n{r.stderr}".lower()
                if r.returncode == 0 or "already" in blob or "уже" in blob:
                    msg = f"Started service {name}"
                    break
            except (OSError, subprocess.SubprocessError, UnicodeError) as exc:
                errors.append(str(exc))
    if not msg and odoo_http_ok():
        msg = "Odoo already listening on :8069"
    if not msg:
        ok_proc, proc_msg = start_odoo_process()
        if ok_proc:
            msg = proc_msg
        else:
            errors.append(proc_msg)
    if not msg:
        return False, "; ".join(errors) or (
            "No Odoo service found. Run Get-Service *odoo* and set odoo_service in talaria_state.json, "
            "or ensure odoo_root points to the Odoo install."
        )
    ok_https, https_msg = start_https_proxy()
    ensure_firewall_rule(DEFAULT_PORT)
    ensure_firewall_rule(https_port())
    if ok_https and https_ok():
        return True, f"{msg}; {https_msg}"
    # Odoo may be up, but phone QR needs :8443 — treat as failure so Control shows a dialog.
    return False, f"{msg}; HTTPS failed: {https_msg}"


def stop_odoo() -> tuple[bool, str]:
    if use_docker_backend():
        compose = compose_dir()
        assert compose is not None
        r = _compose_cmd(compose, "down", timeout=120)
        if r.returncode != 0:
            return False, (r.stderr or r.stdout or "docker compose down failed")[:500]
        return True, "Docker stack stopped (volumes kept)"

    if not is_windows():
        return False, "Without Docker: Stop Odoo only on Windows service"
    stop_https_proxy()
    services = list_odoo_services()
    for name in services:
        r = _run(["sc", "stop", name])
        blob = f"{r.stdout}\n{r.stderr}".lower()
        if r.returncode == 0 or "not been started" in blob or "не запущен" in blob:
            return True, f"Stopped service {name}"
        r = _run(["net", "stop", name])
        if r.returncode == 0:
            return True, f"Stopped service {name}"
    ok_proc, proc_msg = stop_odoo_process()
    if ok_proc:
        return True, proc_msg if not services else f"Services stop failed; {proc_msg}"
    if not services:
        return False, "Odoo service not found (and no odoo-bin pid). Get-Service *odoo*"
    return False, "Failed to stop Odoo"


def open_mobile_hotspot_settings() -> None:
    if not is_windows():
        return
    # ms-settings URI
    subprocess.Popen(["cmd", "/c", "start", "ms-settings:network-mobilehotspot"], shell=False)


def try_set_hotspot(enabled: bool) -> tuple[bool, str]:
    """Best-effort Mobile Hotspot via PowerShell WinRT. Falls back to Settings."""
    if not is_windows():
        return False, "Hotspot только на Windows"
    ps = r"""
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.System.Threading.ThreadPool, Windows.System.Threading, ContentType=WindowsRuntime]
$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]
Function Await($WinRtTask, $ResultType) {
    $asTask = $asTaskGeneric.MakeGenericMethod($ResultType)
    $netTask = $asTask.Invoke($null, @($WinRtTask))
    $netTask.Wait(-1) | Out-Null
    $netTask.Result
}
try {
    $tethering = [Windows.Networking.NetworkOperators.NetworkOperatorTetheringManager, Windows.Networking.NetworkOperators, ContentType=WindowsRuntime]
    $conn = [Windows.Networking.Connectivity.NetworkInformation, Windows.Networking.Connectivity, ContentType=WindowsRuntime]::GetInternetConnectionProfile()
    if (-not $conn) { throw 'Нет активного интернет-профиля для раздачи' }
    $mgr = $tethering::CreateFromConnectionProfile($conn)
    if ($env:TALARIA_HOTSPOT_ENABLE -eq '1') {
        if ($mgr.TetheringOperationalState -ne 1) {
            $null = Await ($mgr.StartTetheringAsync()) ([Windows.Networking.NetworkOperators.NetworkOperatorTetheringOperationResult])
        }
        Write-Output 'ON'
    } else {
        if ($mgr.TetheringOperationalState -eq 1) {
            $null = Await ($mgr.StopTetheringAsync()) ([Windows.Networking.NetworkOperators.NetworkOperatorTetheringOperationResult])
        }
        Write-Output 'OFF'
    }
} catch {
    Write-Output ('FAIL:' + $_.Exception.Message)
}
"""
    env = os.environ.copy()
    env["TALARIA_HOTSPOT_ENABLE"] = "1" if enabled else "0"
    try:
        r = subprocess.run(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", ps],
            **_subprocess_text_kwargs(),
            timeout=40,
            env=env,
            creationflags=subprocess.CREATE_NO_WINDOW,
        )
        out = (r.stdout or "").strip()
        lines = [ln.strip() for ln in out.splitlines() if ln.strip()]
        # WinRT often dumps "Status / Success" tables before our marker.
        if any(ln == "ON" or ln.startswith("ON") for ln in lines) or (
            enabled and re.search(r"\bSuccess\b", out, re.I) and "FAIL:" not in out
        ):
            return True, "Hotspot ON"
        if any(ln == "OFF" or ln.startswith("OFF") for ln in lines):
            return True, "Hotspot OFF"
        if out.startswith("ON") or out.startswith("OFF"):
            return True, out.splitlines()[0]
        # Already in desired state / soft failure: do not scare with a warning popup
        if enabled and detect_hotspot_ipv4():
            return True, "Hotspot ON (already)"
        open_mobile_hotspot_settings()
        return False, (out or r.stderr or "Откройте Параметры → Мобильный хот-спот вручную")[:300]
    except (OSError, subprocess.SubprocessError) as exc:
        open_mobile_hotspot_settings()
        return False, str(exc)


def ensure_firewall_rule(port: int = DEFAULT_PORT) -> tuple[bool, str]:
    if not is_windows():
        return False, "Firewall rule только на Windows"
    name = f"Talaria Odoo {port}"
    # Delete old then add
    _run(["netsh", "advfirewall", "firewall", "delete", "rule", f"name={name}"])
    r = _run(
        [
            "netsh",
            "advfirewall",
            "firewall",
            "add",
            "rule",
            f"name={name}",
            "dir=in",
            "action=allow",
            "protocol=TCP",
            f"localport={port}",
            "profile=any",
        ]
    )
    if r.returncode == 0:
        return True, f"Разрешён входящий TCP {port}"
    return False, r.stderr or r.stdout or "Не удалось добавить правило firewall"


def ensure_firewall_rules() -> tuple[bool, str]:
    a, ma = ensure_firewall_rule(DEFAULT_PORT)
    b, mb = ensure_firewall_rule(https_port())
    return a and b, f"{ma}; {mb}"
