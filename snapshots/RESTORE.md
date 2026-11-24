# Снимки 2026-11-24

## pre-nav-fields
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
