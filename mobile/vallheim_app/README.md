# Vallheim — телефон

Клиент выезда на Flutter. Референс UI/фото: `platform/work/ynmm/flutter_app` (модуль `lib/media`).

Не копия Odoo. Список мероприятий, отпуск (фото + граммы), сверка, приёмка, касса, расчёт.

## Структура

```text
lib/
  media/           # фото из platform: камера in-app, сжатие, галерея
  api/             # JSON-RPC Odoo
  screens/         # экраны
  theme/           # Material 3, seed Vallheim
  app/gate.dart    # вход / bootstrap
```

## Запуск

```bash
cd ~/projects/odoo
./start.sh update vallheim
./start.sh up

cd mobile/vallheim_app
flutter pub get
flutter run
```

| Где приложение | Сервер |
| --- | --- |
| Android-эмулятор | `http://10.0.2.2:8069` |
| Телефон в Wi‑Fi | `http://<IP компьютера>:8069` |
| База | `odoo` |

## Фото

- Захват: sheet «Сделать фото / Выбрать файл» → in-app камера → JPEG (max 2400px, q=98).
- Сохранение: base64 в строку отпуска через `issue_save_emp_lines`.
- Просмотр: превью в списке; с сервера — `issue_line_photo(line_id)` по тапу (без загрузки всех фото в списке).
