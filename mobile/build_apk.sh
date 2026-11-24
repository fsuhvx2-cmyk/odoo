#!/usr/bin/env bash
# Build Android APK via nix-shell (platform-style androidenv) and serve on LAN.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$ROOT/vallheim_app"
DIST="$ROOT/dist"
APK_SRC="$APP/build/app/outputs/flutter-apk/app-release.apk"
APK_DST="$DIST/a.apk"
PORT="${APK_SERVE_PORT:-8888}"

lan_ip() {
  local ip
  ip="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i=1;i<=NF;i++) if ($i=="src") { print $(i+1); exit }}')"
  if [ -n "$ip" ]; then
    echo "$ip"
    return
  fi
  hostname -I 2>/dev/null | awk '{print $1; exit}'
}

read_pubspec_version() {
  local line name code
  line="$(grep '^version:' "$APP/pubspec.yaml" | head -1 | awk '{print $2}')"
  name="${line%%+*}"
  code="${line##*+}"
  echo "$name $code"
}

write_version_manifest() {
  local version_name="$1"
  local version_code="$2"
  local sha256="$3"
  local ip="$4"
  cat > "$DIST/version.json" <<EOF
{
  "android": {
    "latest_version_code": ${version_code},
    "latest_version_name": "${version_name}",
    "min_version_code": ${version_code},
    "file": "a.apk",
    "url": "http://${ip}:${PORT}/a.apk",
    "sha256": "${sha256}"
  }
}
EOF
}

stop_server() {
  if [ -f "$DIST/.http.pid" ]; then
    kill "$(cat "$DIST/.http.pid")" 2>/dev/null || true
    rm -f "$DIST/.http.pid"
  fi
}

build_in_shell() {
  nix-shell "$ROOT/shell.nix" --run "
    set -euo pipefail
    cd '$APP'
    write_local_properties
    flutter pub get
    flutter build apk --release
  "
}

mkdir -p "$DIST"
echo "Building release APK (nix-shell + androidenv)..."
build_in_shell

if [ ! -f "$APK_SRC" ]; then
  echo "APK not found: $APK_SRC" >&2
  exit 1
fi

cp -f "$APK_SRC" "$APK_DST"
read -r VERSION_NAME VERSION_CODE <<< "$(read_pubspec_version)"
SHA256="$(sha256sum "$APK_DST" | awk '{print $1}')"
IP="$(lan_ip)"
write_version_manifest "$VERSION_NAME" "$VERSION_CODE" "$SHA256" "$IP"

echo "APK: $APK_DST ($(du -h "$APK_DST" | awk '{print $1}'))"
echo "Manifest: $DIST/version.json (build $VERSION_NAME+$VERSION_CODE)"
echo "Odoo endpoint: /vallheim/app/version (тот же хост :8069)"

stop_server
cd "$DIST"
nohup python3 -m http.server "$PORT" --bind 0.0.0.0 >/dev/null 2>&1 &
echo $! > "$DIST/.http.pid"

echo ""
echo "Скачать с телефона в той же Wi‑Fi сети:"
echo "  http://${IP}:${PORT}/a.apk"
echo "  http://${IP}:${PORT}/version.json"
echo ""
echo "Odoo на телефоне: http://${IP}:8069"
