# Talaria on Windows (LEGACY — Odoo installer)

**Preferred:** Docker stack — see [`../docker/README_RU.md`](../docker/README_RU.md).  
This file is the old path: official **Odoo 18 Windows installer** + PowerShell deploy.

## Do I need to create a database?

**Yes, once.** The script does **not** create the Odoo database.

1. Install Odoo → open `http://127.0.0.1:8069`
2. Create a database (recommended name: `odoo`)
3. Remember admin login/password (this is for the web app, not PostgreSQL)
4. Then run `install_all.ps1` (or create DB first, then re-run if module update failed)

PostgreSQL password was set during the Odoo installer; it is already in `odoo.conf`. You normally do not type it again.

## Download

Готовый бандл в репозитории: [`talaria-windows-bundle.zip`](./talaria-windows-bundle.zip)  
(raw: `https://github.com/fsuhvx2-cmyk/odoo/raw/main/windows/talaria-windows-bundle.zip` — после merge в `main`).

Пересборка: `windows/build_bundle.sh` → артефакт также в `windows/dist/` (папка в gitignore).

## Install (Admin PowerShell)

1. Extract `talaria-windows-bundle.zip`
2. Open the folder that contains `install_all.ps1` **and** `payload\addons\vallheim`
3. Run:

```powershell
cd C:\talaria-windows-bundle
Set-ExecutionPolicy -Scope Process Bypass
.\install_all.ps1 -OdooRoot "C:\Program Files\Odoo 18.0.20241229" -DbName odoo
```

Script only deploys files (addon, web, HTTPS, conf, shortcut, firewall).  
**Module install is manual** (CLI `-i/-u` removed — it broke on Windows Python):

1. Start Odoo → `http://127.0.0.1:8069` (create DB `odoo` if needed)
2. Developer mode → Apps → Update Apps List → install **Vallheim**
3. Talaria Control → Start → phone QR `https://IP:8443/app/`

## Daily use

1. Desktop shortcut **Talaria** → Talaria Control
2. **Start Odoo**
3. LAN or Hotspot → scan QR (`https://IP:8443/app/`) → accept certificate once

## Scripts (ASCII only)

| File | Role |
|------|------|
| `install_all.ps1` | Deploy + shortcut + firewall (use this) |
| `deploy_addon.ps1` | Calls `install_all.ps1` |
| `create_shortcut.ps1` | Shortcut only |
| `ensure_firewall.ps1` | Ports 8069 + 8443 |
