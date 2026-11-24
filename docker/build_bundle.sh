#!/usr/bin/env bash
# Assemble talaria-docker-bundle.zip (run from repo; needs mobile/dist/web built)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/docker/dist"
STAGE="$OUT/talaria-docker-bundle"

if [ ! -f "$ROOT/mobile/dist/web/index.html" ]; then
  echo "Build web first: mobile/build_web.sh" >&2
  exit 1
fi

rm -rf "$STAGE"
mkdir -p "$STAGE/docker" "$STAGE/addons" "$STAGE/mobile/dist" "$STAGE/certs" "$STAGE/windows/control"

cp -a "$ROOT/docker/docker-compose.yml" "$STAGE/docker/"
cp -a "$ROOT/docker/odoo.conf" "$STAGE/docker/"
cp -a "$ROOT/docker/.env.example" "$STAGE/docker/"
cp -a "$ROOT/docker/.env" "$STAGE/docker/"
cp -a "$ROOT/docker/"*.sh "$STAGE/docker/" 2>/dev/null || true
cp -a "$ROOT/docker/"*.ps1 "$STAGE/docker/"
cp -a "$ROOT/docker/README_RU.md" "$STAGE/docker/"
cp -a "$ROOT/docker/README_RU.md" "$STAGE/README_RU.md"

cp -a "$ROOT/addons/vallheim" "$STAGE/addons/"
cp -a "$ROOT/mobile/dist/." "$STAGE/mobile/dist/"
cp -a "$ROOT/https_proxy.py" "$STAGE/"
cp -a "$ROOT/certs/cert.pem" "$STAGE/certs/"
cp -a "$ROOT/certs/key.pem" "$STAGE/certs/"

cp -a "$ROOT/windows/control/talaria_net.py" "$STAGE/windows/control/"
cp -a "$ROOT/windows/control/talaria_control.py" "$STAGE/windows/control/"
cp -a "$ROOT/windows/control/__main__.py" "$STAGE/windows/control/"
cp -a "$ROOT/windows/control/requirements.txt" "$STAGE/windows/control/"
cp -a "$ROOT/windows/control/run_control.ps1" "$STAGE/windows/control/"

# State for Control: docker backend
python3 - <<PY
import json
from pathlib import Path
p = Path("$STAGE/talaria_state.example.json")
p.write_text(json.dumps({
    "backend": "docker",
    "compose_dir": "",  # set after extract, or Control auto-discovers ./docker
    "http_port": 8069,
    "https_port": 8443,
    "talaria_home": r"C:\\Talaria",
}, indent=2) + "\n", encoding="utf-8")
PY

mkdir -p "$OUT"
ZIP="$OUT/talaria-docker-bundle.zip"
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
print("wrote", zip_path)
PY
ls -lh "$ZIP"
