#!/usr/bin/env bash
# Install/update vallheim into DB (uses Odoo image Python — not system py)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"
DB="${ODOO_DB:-odoo}"
if [ -f .env ]; then
  # shellcheck disable=SC1091
  set -a
  # shellcheck source=/dev/null
  source .env
  set +a
  DB="${ODOO_DB:-odoo}"
fi
echo "Installing vallheim on database: $DB"
docker compose up -d db
docker compose run --rm odoo odoo -d "$DB" -i vallheim --stop-after-init
echo "OK. Then: docker compose up -d"
docker compose up -d
