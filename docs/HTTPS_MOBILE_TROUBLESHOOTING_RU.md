# HTTPS / мобильный `/app/` — разбор типовых сбоев

Заметки со стенда NixOS (Talaria / Vallheim), декабрь 2026.

## Как устроено

```text
телефон / браузер
    │
    │  https://<LAN-IP>:8443/app/   ← live-камера нужен именно HTTPS
    ▼
https_proxy.py  (:8443, TLS)
    │
    │  http://127.0.0.1:8069
    ▼
Odoo + модуль vallheim  (:8069)
    │
    └── раздаёт Flutter из vallheim_releases_dir/…/mobile/dist/web
```

- HTTP `:8069` — UI Odoo и `/app/` без live-камеры в браузере на LAN.
- HTTPS `:8443` — тот же `/app/`, плюс `getUserMedia` (камера).

Запуск: `./start.sh up` (поднимает Postgres при необходимости, Odoo, затем HTTPS-прокси).

Обновление с GitHub: `./update_stand.sh` (см. `README.md`).

## Симптом: «нет соединения» / `NS_ERROR_NET_EMPTY_RESPONSE`

### Главная причина (частый кейс)

**Прокси на `:8443` жив, Odoo на `:8069` в момент запроса — нет.**

1. Телефон открывает `https://IP:8443/app/`.
2. `https_proxy.py` принимает TLS и идёт на `127.0.0.1:8069`.
3. Odoo ещё не поднялся / упал → `ConnectionRefusedError: Connect call failed ('127.0.0.1', 8069)`.
4. Старый прокси рвал TLS **без HTTP-ответа**.
5. Клиент видел пустой обрыв: Firefox `NS_ERROR_NET_EMPTY_RESPONSE`, на мобиле «нет соединения».
6. В логе рядом: `SSL: APPLICATION_DATA_AFTER_CLOSE_NOTIFY` — побочный шум при грубом `wait_closed()`.

**Исправление в коде (PR fix https_proxy):**

- при недоступном upstream прокси отвечает **HTTP 502** с текстом, а не empty close;
- `start.sh up` ждёт готовности `http://127.0.0.1:8069/web/login` перед стартом HTTPS.

### Что это не было

- Не баг live-таблицы отпуска и не баг камеры Flutter.
- Не «Hiddify внутри `https_proxy.py`»: в скрипте обхода Hiddify нет (там только TLS→Odoo и ASCII-print под Windows).
- Hiddify/Clash на **ПК** может мешать `curl`/`Firefox` на самой машине через env:

  ```text
  https_proxy=http://127.0.0.1:12334
  no_proxy=localhost,127.0.0.0/8,::1
  ```

  Тогда `https://127.0.0.1:8443` работает (localhost в no_proxy), а `https://192.168.x.x:8443` уходит в мёртвый `12334`.  
  **Телефон этот env не использует** — он ходит на LAN напрямую.

## Другие частые ловушки стенда

| Симптом | Причина | Что сделать |
|---|---|---|
| `/app/` → 404 | `vallheim_releases_dir` указывает не туда (например `/home/...`, а сборка на DATA) | Выровнять путь в `odoo.conf` с реальным `mobile/dist` |
| HTML со старым `?v=22` | Собрали web в одном каталоге, Odoo читает другой | Один корень проекта; `mobile/build_web.sh` + перезапуск |
| `fe_sendauth: no password supplied` | `db_host=127.0.0.1` без пароля / чужой Postgres на `:5432` | Проверить `docker ps` и кто слушает 5432; совместить `odoo.conf` с нужной БД |
| На `:5432` «не та» БД | Например `ynmm-postgres` проброшен наружу, `talaria-db-1` — только внутри Docker | Один Postgres на порт; для хостового Odoo пробросить нужный контейнер или использовать локальный `pg_ctl` |
| Камера чёрная, снимок есть | Flutter web + `ClipRRect` вокруг `CameraPreview` | Live-рамка без clip; открывать HTTPS `:8443` |
| После отпуска нельзя «Идёт» | Раньше `action_start` блокировал, если `today > date_to`; или отпуск не сверен (`draft`) | Сверить отпуск → статус документа `done` / «На площадке»; дата окончания больше не стопорит старт; смотрите `start_blocked_reason` |

## Диагностика (одной пачкой)

```bash
cd ~/projects/odoo   # или ваш корень репо

./start.sh status
ss -tlnp | grep -E '8069|8443|5432'

curl -s -o /dev/null -w 'http_app=%{http_code}\n' http://127.0.0.1:8069/app/
curl -sk -o /dev/null -w 'https_app=%{http_code}\n' https://127.0.0.1:8443/app/
curl -s http://127.0.0.1:8069/app/ | grep flutter_bootstrap

# без системного прокси (Hiddify/Clash на ПК):
curl --noproxy '*' -sk -o /dev/null -w 'lan8443=%{http_code}\n' https://192.168.1.90:8443/app/
curl --noproxy '*' -s  -o /dev/null -w 'lan8069=%{http_code}\n'  http://192.168.1.90:8069/app/

tail -n 40 ~/.local/share/odoo-pg/log/https_proxy.log
grep -E 'vallheim_releases_dir|db_host|db_user|db_name' odoo.conf
```

## Правильные URL

- Планшет (камера): `https://<LAN-IP>:8443/app/` — один раз принять self-signed cert.
- Обход прокси для проверки связи: `http://<LAN-IP>:8069/web/login` и `/app/`.
- Нельзя: `http://…:8443/…`, `https://…:8069/…`.

## Если снова «не заходит» с телефона

1. `./start.sh status` — оба порта 200.
2. С телефона тот же Wi‑Fi, VPN выключен.
3. Сначала HTTP login; если HTTP мёртв — сеть/файрвол, не Flutter.
4. Лог прокси: ищем `upstream … refused` / `502` → поднять Odoo и `./start.sh https` или полный `up`.
