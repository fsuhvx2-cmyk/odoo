#!/usr/bin/env bash
# Odoo 18 local — start / stop / status (LAN HTTP + HTTPS :8443 for web camera)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF="$ROOT/odoo.conf"
PGDATA="${ODOO_PGDATA:-$HOME/.local/share/odoo-pg/data}"
PGLOG="${ODOO_PGLOG:-$HOME/.local/share/odoo-pg/log}"
CERT_DIR="$ROOT/certs"
mkdir -p "$PGLOG" "$CERT_DIR"

odoo_bin="$(readlink -f "$(command -v odoo)")"
odoo_root="$(dirname "$(dirname "$odoo_bin")")"
CORE_ADDONS="$(echo "$odoo_root"/lib/python*/site-packages/odoo/addons)"
ADDONS_PATH="${CORE_ADDONS},${ROOT}/addons"

lan_ip() {
  ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i=1;i<=NF;i++) if ($i=="src") {print $(i+1); exit}}'
}

stop_https() {
  pkill -f 'https_proxy.py' 2>/dev/null || true
  rm -f "$PGLOG/https_proxy.pid"
}

# Self-signed cert with current LAN IP (browsers still warn — accept once for camera).
ensure_https_certs() {
  if [ -f "$CERT_DIR/cert.pem" ] && [ -f "$CERT_DIR/key.pem" ]; then
    # Prefer existing certs when openssl is unavailable (Nix/minimal PATH).
    if ! command -v openssl >/dev/null 2>&1; then
      return 0
    fi
  elif ! command -v openssl >/dev/null 2>&1; then
    echo "WARN: openssl not found and certs/ missing — HTTPS camera unavailable" >&2
    return 1
  fi
  local ip cnf
  ip="$(lan_ip)"
  cnf="$CERT_DIR/san.runtime.cnf"
  {
    cat <<EOF
[req]
default_bits = 2048
prompt = no
default_md = sha256
req_extensions = req_ext
distinguished_name = dn
[dn]
CN = vallheim-lan
O = Vallheim
[req_ext]
subjectAltName = @alt
[alt]
DNS.1 = localhost
IP.1 = 127.0.0.1
EOF
    if [ -n "${ip:-}" ]; then
      echo "IP.2 = ${ip}"
    fi
  } >"$cnf"
  if ! openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "$CERT_DIR/key.pem" \
    -out "$CERT_DIR/cert.pem" \
    -days 825 \
    -config "$cnf" \
    -extensions req_ext >/dev/null 2>&1; then
    echo "WARN: openssl cert regen failed — using existing certs if any" >&2
    [ -f "$CERT_DIR/cert.pem" ] && [ -f "$CERT_DIR/key.pem" ]
  fi
}

start_https() {
  if ! ensure_https_certs; then
    return 1
  fi
  stop_https
  nohup python3 "$ROOT/https_proxy.py" \
    --host 0.0.0.0 --port 8443 \
    --cert "$CERT_DIR/cert.pem" --key "$CERT_DIR/key.pem" \
    >>"$PGLOG/https_proxy.log" 2>&1 &
  echo $! >"$PGLOG/https_proxy.pid"
}

cmd="${1:-up}"

case "$cmd" in
  up|start)
    if ! pg_isready -h 127.0.0.1 -p 5432 >/dev/null 2>&1; then
      pg_ctl -D "$PGDATA" -l "$PGLOG/pg_ctl.log" start
    fi
    if ss -tlnp 2>/dev/null | grep -q ':8069 '; then
      echo "Odoo already listening on :8069"
    else
      nohup odoo -c "$CONF" --addons-path="$ADDONS_PATH" --logfile="$PGLOG/odoo.log" >/dev/null 2>&1 &
      echo "Odoo starting (pid $!)…"
    fi
    # HTTPS proxy must not start until Odoo accepts :8069 — otherwise mobile gets empty TLS / NS_ERROR.
    for _i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
      if curl -s -o /dev/null --max-time 1 http://127.0.0.1:8069/web/login >/dev/null 2>&1; then
        break
      fi
      sleep 1
    done
    if ! curl -s -o /dev/null --max-time 2 http://127.0.0.1:8069/web/login >/dev/null 2>&1; then
      echo "WARN: Odoo :8069 not ready — HTTPS proxy will answer 502 until Odoo is up"
    fi
    if start_https; then
      :
    else
      echo "WARN: HTTPS :8443 not started (camera needs https://…:8443/app/)"
    fi
    ip="$(lan_ip)"
    echo "UI:     http://127.0.0.1:8069"
    echo "HTTPS:  https://127.0.0.1:8443  (self-signed — для live-камеры в браузере)"
    if [ -n "${ip:-}" ]; then
      echo "LAN:    http://${ip}:8069"
      echo "App:    http://${ip}:8069/app/"
      echo "Camera: https://${ip}:8443/app/  ← откройте это на планшете, примите сертификат"
    fi
    echo "login: admin / admin"
    ;;
  https)
    # Only (re)start TLS proxy — Odoo must already be up.
    start_https
    ip="$(lan_ip)"
    echo "HTTPS proxy on :8443"
    if [ -n "${ip:-}" ]; then
      echo "Camera: https://${ip}:8443/app/"
    else
      echo "Camera: https://127.0.0.1:8443/app/"
    fi
    ;;
  down|stop)
    stop_https
    pkill -f '\.odoo-wrapped|/bin/odoo' 2>/dev/null || true
    if pg_isready -h 127.0.0.1 -p 5432 >/dev/null 2>&1; then
      if [ -S "$HOME/.local/share/odoo-pg/run/.s.PGSQL.5432" ] || \
         grep -q "odoo-pg" "$PGDATA/postgresql.conf" 2>/dev/null; then
        pg_ctl -D "$PGDATA" stop -m fast || true
      fi
    fi
    echo "stopped"
    ;;
  status)
    ss -tlnp 2>/dev/null | grep -E '8069|8443|5432' || echo 'ports: none'
    pg_isready -h 127.0.0.1 -p 5432 || true
    curl -s -o /dev/null -w 'odoo=%{http_code}\n' --max-time 3 \
      http://127.0.0.1:8069/web/login || echo 'odoo=fail'
    curl -sk -o /dev/null -w 'https=%{http_code} app=%{http_code}\n' --max-time 3 \
      https://127.0.0.1:8443/web/login https://127.0.0.1:8443/app/ || echo 'https=fail'
    ;;
  logs)
    tail -n "${2:-80}" "$PGLOG/odoo.log"
    ;;
  install|update)
    MODULES="${2:-vallheim}"
    flag="-i"
    [ "$cmd" = "update" ] && flag="-u"
    if ! pg_isready -h 127.0.0.1 -p 5432 >/dev/null 2>&1; then
      pg_ctl -D "$PGDATA" -l "$PGLOG/pg_ctl.log" start
    fi
    was_running=false
    if ss -tlnp 2>/dev/null | grep -q ':8069 '; then
      was_running=true
      pkill -f '\.odoo-wrapped|/bin/odoo' 2>/dev/null || true
      sleep 1
    fi
    odoo -c "$CONF" --addons-path="$ADDONS_PATH" -d odoo --no-http "$flag" "$MODULES" --stop-after-init
    if [ "$was_running" = true ]; then
      nohup odoo -c "$CONF" --addons-path="$ADDONS_PATH" --logfile="$PGLOG/odoo.log" >/dev/null 2>&1 &
      echo "Odoo restarted (pid $!) after module $cmd"
      start_https
    fi
    ;;
  *)
    echo "Usage: $0 {up|down|status|logs|https|install|update}"
    exit 1
    ;;
esac
