# Goods wizard v1 (архив)

Снимок реализации отпуска/приёмки **до переработки v2** (2026-08-31).

## Что сохранено

- `widgets/goods/` — wizard, таблица, summary, progress bar, nomenclature, camera
- `screens/goods/` — admin/employee/document screens, mixin
- `services/goods_entry_prefs.dart`

## Модель v1 (устарела)

- Два уровня: «Подтвердить» → локальный `_lines`, «Отправить» → сервер
- Слот «новая строка» (`index >= lines.length`)
- Стрелки ← → автокоммитят валидную форму
- «Итого» включало неподтверждённый черновик

## Восстановление

Скопировать файлы обратно из этой папки в `lib/` (сохранив структуру путей).
