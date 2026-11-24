#!/usr/bin/env bash
# Start Talaria Docker stack (Odoo + Postgres + HTTPS :8443)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"
docker compose up -d
# Hint file for Talaria Control (optional)
STATE_DIR="${TALARIA_HOME:-$HOME/Talaria}"
mkdir -p "$STATE_DIR"
python3 - <<PY
import json
from pathlib import Path
p = Path("$STATE_DIR") / "talaria_state.json"
p.write_text(json.dumps({
    "backend": "docker",
    "compose_dir": "$ROOT",
    "http_port": 8069,
    "https_port": 8443,
    "talaria_home": "$STATE_DIR",
}, indent=2) + "\n", encoding="utf-8")
print("state:", p)
PY
echo ""
echo "Odoo UI:  http://127.0.0.1:8069"
echo "App HTTP: http://127.0.0.1:8069/app/"
echo "App HTTPS (camera): https://127.0.0.1:8443/app/"
echo "First time: create DB in browser, then ./install_module.sh"
