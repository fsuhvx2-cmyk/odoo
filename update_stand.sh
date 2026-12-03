#!/usr/bin/env bash
# Обновить стенд с GitHub: pull → (web build) → update vallheim → restart.
#
# Примеры:
#   ./update_stand.sh              # smart: pull + build/web если надо + модуль + restart
#   ./update_stand.sh --force-web  # всегда пересобрать Flutter web
#   ./update_stand.sh --skip-web   # не трогать mobile/dist
#   ./update_stand.sh --skip-module
#   ./update_stand.sh --no-restart
#   ./update_stand.sh --branch main
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

BRANCH="main"
REMOTE="origin"
FORCE_WEB=0
SKIP_WEB=0
SKIP_MODULE=0
NO_RESTART=0
ALLOW_DIRTY=0

usage() {
  sed -n '2,12p' "$0" | sed 's/^# \?//'
  exit "${1:-0}"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --branch) BRANCH="${2:?}"; shift 2 ;;
    --remote) REMOTE="${2:?}"; shift 2 ;;
    --force-web) FORCE_WEB=1; shift ;;
    --skip-web) SKIP_WEB=1; shift ;;
    --skip-module) SKIP_MODULE=1; shift ;;
    --no-restart) NO_RESTART=1; shift ;;
    --allow-dirty) ALLOW_DIRTY=1; shift ;;
    -h|--help) usage 0 ;;
    *)
      echo "Неизвестный флаг: $1" >&2
      usage 1
      ;;
  esac
done

lan_ip() {
  ip -4 route get 1.1.1.1 2>/dev/null \
    | awk '{for (i=1;i<=NF;i++) if ($i=="src") { print $(i+1); exit }}'
}

echo "==> Каталог: $ROOT"
echo "==> Ветка:   $REMOTE/$BRANCH"

# --- git ---
if [[ "$ALLOW_DIRTY" -ne 1 ]]; then
  if [[ -n "$(git status --porcelain)" ]]; then
    echo "Рабочее дерево грязное. Закоммитьте/уберите правки или: --allow-dirty" >&2
    git status -sb >&2
    exit 1
  fi
fi

git fetch "$REMOTE" "$BRANCH"
OLD_SHA="$(git rev-parse HEAD)"
git checkout "$BRANCH"
# Быстрая перемотка на origin; локальные коммиты поверх origin — стоп.
if ! git merge-base --is-ancestor HEAD "$REMOTE/$BRANCH"; then
  echo "Локальный $BRANCH разошёлся с $REMOTE/$BRANCH. Сделайте reset/rebase вручную." >&2
  echo "  git reset --hard $REMOTE/$BRANCH   # если локальное не нужно" >&2
  exit 1
fi
git pull --ff-only "$REMOTE" "$BRANCH"
NEW_SHA="$(git rev-parse HEAD)"

if [[ "$OLD_SHA" == "$NEW_SHA" ]]; then
  echo "==> Git: уже на $NEW_SHA (новых коммитов нет)"
  CHANGED_ALL=""
else
  echo "==> Git: $OLD_SHA → $NEW_SHA"
  CHANGED_ALL="$(git diff --name-only "$OLD_SHA" "$NEW_SHA" || true)"
  echo "$CHANGED_ALL" | sed 's/^/    /' | head -n 40
  if [[ "$(echo "$CHANGED_ALL" | wc -l)" -gt 40 ]]; then
    echo "    …"
  fi
fi

need_web=0
need_module=0

if [[ "$FORCE_WEB" -eq 1 ]]; then
  need_web=1
elif [[ "$SKIP_WEB" -eq 1 ]]; then
  need_web=0
elif [[ -n "$CHANGED_ALL" ]] && echo "$CHANGED_ALL" | grep -qE '^mobile/'; then
  need_web=1
elif [[ ! -f "$ROOT/mobile/dist/web/index.html" ]]; then
  echo "==> Web: dist отсутствует — соберём"
  need_web=1
fi

if [[ "$SKIP_MODULE" -eq 1 ]]; then
  need_module=0
elif [[ -n "$CHANGED_ALL" ]] && echo "$CHANGED_ALL" | grep -qE '^addons/vallheim/|^https_proxy\.py$|^start\.sh$'; then
  # https_proxy/start.sh не требуют -u модуля, но vallheim — да
  if echo "$CHANGED_ALL" | grep -qE '^addons/vallheim/'; then
    need_module=1
  fi
elif [[ "$OLD_SHA" == "$NEW_SHA" ]]; then
  need_module=0
fi

# Если это первый запуск после clone и модуль ещё не ставили — пользователь
# сам сделает install; здесь только -u при изменениях addons.

# --- web build ---
if [[ "$need_web" -eq 1 ]]; then
  echo "==> Сборка Flutter web (mobile/build_web.sh)…"
  "$ROOT/mobile/build_web.sh"
else
  echo "==> Web: пропуск (нет изменений mobile/ и есть dist; --force-web чтобы собрать)"
fi

# --- module update ---
if [[ "$need_module" -eq 1 ]]; then
  echo "==> Обновление модуля vallheim…"
  "$ROOT/start.sh" update vallheim
else
  echo "==> Модуль: пропуск (нет изменений addons/vallheim/; или --skip-module)"
fi

# --- restart ---
if [[ "$NO_RESTART" -eq 1 ]]; then
  echo "==> Restart: пропуск (--no-restart)"
else
  echo "==> Перезапуск стенда…"
  "$ROOT/start.sh" down || true
  "$ROOT/start.sh" up
  "$ROOT/start.sh" status || true
fi

IP="$(lan_ip)"
echo
echo "Готово."
echo "  UI:     http://127.0.0.1:8069"
echo "  App:    http://${IP:-127.0.0.1}:8069/app/"
echo "  Camera: https://${IP:-127.0.0.1}:8443/app/"
echo "  SHA:    $(git rev-parse --short HEAD)"
