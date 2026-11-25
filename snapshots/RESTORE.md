# Снимки

## win-with-master-data
Windows-дамп Odoo 18 с номенклатурой и пользователями из `odoo_test.sql`.  
Файл: `snapshots/win-with-master-data.zip` (восстановление как обычный Odoo dump).  
Описание: `snapshots/win-with-master-data/README_RU.md`.  
Скрипт пересборки: `scripts/merge_win_dump_from_odoo_test.py`.

## pre-nav-fields (2026-11-24)
Состояние **до** правок меню/города/площадки.
- `mobile-dist-web/` — рабочий веб с `base href=/app/`

Откат только веба:
```bash
./snapshots/restore_pre_nav_web.sh
```

## with-nav-fields
Состояние **после** правок (поиск+создание города/площадки, адаптивное меню), веб уже с правильным `/app/`.
- `files/` — исходники dart/py
- `mobile-dist-web/` — собранный веб

Восстановить веб с новыми полями:
```bash
rsync -a --delete snapshots/2026-11-24-with-nav-fields/mobile-dist-web/ mobile/dist/web/
```
