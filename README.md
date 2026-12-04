# Odoo (локальный стенд)

Учебный / черновой стенд склада и выездных мероприятий (дегустация).  
Пакет: системный `odoo18` (Nix). Данные БД — в `~/.local/share/odoo-pg/`.

## Запуск

```bash
cd ~/projects/odoo
./start.sh up
```

- UI: http://127.0.0.1:8069  
- Логин: `admin` / `admin`

```bash
./start.sh status
./start.sh down
./start.sh logs
./start.sh install vallheim   # первый раз
./start.sh update vallheim    # после правок модуля
```

Обновить стенд с GitHub одной командой (pull → web при необходимости → `-u vallheim` → restart):

```bash
./update_stand.sh
# ./update_stand.sh --force-web
# ./update_stand.sh --branch main --allow-dirty
```

## Структура

```text
odoo/
  odoo.conf
  start.sh
  addons/vallheim/           # мероприятия филиала (кастом)
  mobile/vallheim_app/       # Flutter-телефон (не копия UI Odoo)
  DATA.txt
  docs/
  scripts/
```

## Windows / сервер (рекомендуется Docker)

См. [`docker/README_RU.md`](docker/README_RU.md): `docker/up.sh` или `docker/up.ps1`.  
Сборка zip: `docker/build_bundle.sh` → `docker/dist/talaria-docker-bundle.zip`.

Legacy (Odoo Windows installer): [`windows/README_INSTALL_RU.md`](windows/README_INSTALL_RU.md),  
бандл: [`windows/talaria-windows-bundle.zip`](windows/talaria-windows-bundle.zip).

## Документы

Телефон / iPhone: браузер по QR на `/app/` (Flutter web). APK опционально.  
Live-камера: `https://<LAN-IP>:8443/app/` (не HTTP `:8069`).

- `docs/HTTPS_MOBILE_TROUBLESHOOTING_RU.md` — «нет соединения» / `NS_ERROR_NET_EMPTY_RESPONSE`, прокси `:8443`, Hiddify, пути `/app/`
- `docs/LEARNING_2_WEEKS.md` — блок «2 недели»: курсы (RU) + схемы запуска Postgres в Docker
- `docs/odoo_modules_installed_ru.csv` — установленные модули (RU)
- `docs/odoo_modules_functions_ru.csv` — все модули пакета (RU)
