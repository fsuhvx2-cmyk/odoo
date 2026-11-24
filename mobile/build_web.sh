#!/usr/bin/env bash
# Build Flutter web client and publish under Odoo /app/.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$ROOT/vallheim_app"
DIST="$ROOT/dist/web"

build_in_shell() {
  if command -v flutter >/dev/null 2>&1; then
    (cd "$APP" && flutter pub get && flutter build web --release --base-href /app/ --pwa-strategy none --no-web-resources-cdn)
    return
  fi
  nix-shell "$ROOT/shell.nix" --run "
    set -euo pipefail
    cd '$APP'
    flutter pub get
    flutter build web --release --base-href /app/ --pwa-strategy none --no-web-resources-cdn
  "
}

echo "Building Flutter web..."
build_in_shell

SRC="$APP/build/web"
if [ ! -f "$SRC/index.html" ]; then
  echo "Web build missing: $SRC/index.html" >&2
  exit 1
fi

rm -rf "$DIST"
mkdir -p "$DIST"
cp -a "$SRC"/. "$DIST"/
# No PWA cache: remove SW artifact if Flutter still emitted it.
rm -f "$DIST/flutter_service_worker.js"

# Bust tablet caches: pin script URL to build number.
BUILD="$(python3 -c "import json; print(json.load(open('$DIST/version.json')).get('build_number','0'))" 2>/dev/null || echo 0)"
if [ -f "$DIST/index.html" ]; then
  sed -i "s|flutter_bootstrap.js|flutter_bootstrap.js?v=${BUILD}|g" "$DIST/index.html"
fi

IP="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i=1;i<=NF;i++) if ($i=="src") { print $(i+1); exit }}')"
echo "Web: $DIST"
echo "URL:    http://${IP:-127.0.0.1}:8069/app/?v=${BUILD}"
echo "Camera: https://${IP:-127.0.0.1}:8443/app/  (live preview; accept self-signed cert)"
