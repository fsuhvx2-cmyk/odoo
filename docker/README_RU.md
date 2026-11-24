# Talaria Docker (рекомендуемый способ на Windows)

Стек: **Postgres 16 + Odoo 18 + HTTPS :8443** (живая камера в браузере).  
Официальный Odoo Windows installer — **legacy** (см. `windows/README_INSTALL_RU.md`).

## Требования

- [Docker Desktop](https://www.docker.com/products/docker-desktop/) (WSL2)
- Распакованный репозиторий / `talaria-docker-bundle` с папками `docker/`, `addons/vallheim`, `mobile/dist`, `certs/`, `https_proxy.py`

## Быстрый старт

```powershell
cd C:\path\to\odoo\docker
.\up.ps1
```

Linux / macOS:

```bash
cd docker
./up.sh
```

1. Откройте `http://127.0.0.1:8069` — создайте БД (имя `odoo`, master password из `odoo.conf`: по умолчанию `admin`).
2. Установите модуль:

```powershell
.\install_module.ps1
```

```bash
./install_module.sh
```

3. Телефон: `https://<IP-ПК>:8443/app/` — один раз принять самоподписанный сертификат.
4. Остановка (данные в volumes **сохраняются**):

```powershell
.\down.ps1
```

## Адреса

| URL | Назначение |
|-----|------------|
| `http://127.0.0.1:8069` | Odoo UI |
| `http://127.0.0.1:8069/app/` | Talaria web (без live-камеры на LAN IP) |
| `https://<IP>:8443/app/` | Talaria + **live camera** |

## Talaria Control

Ярлык / `windows/control`: **Start** = `docker compose up -d`, **Stop** = `down`, QR = `https://IP:8443/app/`.  
Нужны Docker Desktop и обнаруженный `docker/docker-compose.yml` (рядом с репо).

## Данные

Volumes: `talaria_odoo-db-data`, `talaria_odoo-web-data`.  
`compose down` их не удаляет. Полный сброс: `docker compose down -v` (осторожно).

## Пароли

Правьте [`odoo.conf`](odoo.conf) и [`.env`](.env) до первого `up` (db_password / admin_passwd).
