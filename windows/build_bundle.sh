#!/usr/bin/env bash
# Assemble talaria-windows-bundle.zip from repo (run on Linux/CI or Git Bash).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WIN="$ROOT/windows"
OUT="$WIN/dist"
STAGE="$OUT/talaria-windows-bundle"

rm -rf "$STAGE"
mkdir -p "$STAGE/payload/addons" "$STAGE/payload/releases" "$STAGE/control"

# Addon
cp -a "$ROOT/addons/vallheim" "$STAGE/payload/addons/"

# Web client
if [ ! -f "$ROOT/mobile/dist/web/index.html" ]; then
  echo "WARNING: mobile/dist/web missing — run mobile/build_web.sh first" >&2
  mkdir -p "$STAGE/payload/releases/web"
  echo "<html><body>Build Flutter web</body></html>" >"$STAGE/payload/releases/web/index.html"
else
  cp -a "$ROOT/mobile/dist/web" "$STAGE/payload/releases/"
fi

# Scripts + docs (ASCII PowerShell; install_all.ps1 is the main entry)
cp -a "$WIN/README_INSTALL_RU.md" "$STAGE/"
cp -a "$WIN/talaria.conf.template" "$STAGE/"
cp -a "$WIN/install_all.ps1" "$STAGE/"
cp -a "$WIN/deploy_addon.ps1" "$STAGE/"
cp -a "$WIN/create_shortcut.ps1" "$STAGE/"
cp -a "$WIN/ensure_firewall.ps1" "$STAGE/"

# Control (source; .exe built on Windows via build_exe.ps1)
cp -a "$WIN/control/talaria_net.py" "$STAGE/control/"
cp -a "$WIN/control/talaria_control.py" "$STAGE/control/"
cp -a "$WIN/control/__main__.py" "$STAGE/control/"
cp -a "$WIN/control/requirements.txt" "$STAGE/control/"
cp -a "$WIN/control/build_exe.ps1" "$STAGE/control/"
if [ -f "$WIN/control/TalariaControl.exe" ]; then
  cp -a "$WIN/control/TalariaControl.exe" "$STAGE/control/"
fi

# HTTPS reverse proxy + self-signed certs (QR → :8443 for live camera)
mkdir -p "$STAGE/https/certs"
cp -a "$ROOT/https_proxy.py" "$STAGE/https/"
cp -a "$ROOT/certs/cert.pem" "$STAGE/https/certs/"
cp -a "$ROOT/certs/key.pem" "$STAGE/https/certs/"
if [ -f "$ROOT/certs/san.cnf" ]; then
  cp -a "$ROOT/certs/san.cnf" "$STAGE/https/certs/"
fi

# Version stamp
python3 - <<PY
from datetime import datetime, timezone
from pathlib import Path
p = Path("$STAGE/VERSION.txt")
p.write_text(f"talaria-windows-bundle\nbuilt={datetime.now(timezone.utc).isoformat()}\n", encoding="utf-8")
PY

mkdir -p "$OUT"
ZIP="$OUT/talaria-windows-bundle.zip"
rm -f "$ZIP"
python3 - <<PY
import zipfile
from pathlib import Path
root = Path("$STAGE")
zip_path = Path("$ZIP")
with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as zf:
    for path in root.rglob("*"):
        if path.is_file():
            zf.write(path, path.relative_to(root.parent).as_posix())
print("wrote", zip_path, "files", sum(1 for _ in root.rglob('*') if _.is_file()))
PY
echo "Bundle: $ZIP"
ls -lh "$ZIP"
