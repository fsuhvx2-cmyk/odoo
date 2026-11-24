#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
rsync -a --delete "$ROOT/snapshots/2026-11-24-pre-nav-fields/mobile-dist-web/" "$ROOT/mobile/dist/web/"
echo "Restored pre-nav web to mobile/dist/web/"
echo "Open http://127.0.0.1:8069/app/ (hard refresh)"
