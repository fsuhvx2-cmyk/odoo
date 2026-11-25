# Windows dump + мастер-данные из odoo_test.sql

Исходный дамп с Windows (пустая номенклатура, только системные пользователи)
дополнен данными из `odoo_test.sql`. Restore проверен локально в Postgres 16.

## Что добавлено

**Пользователи** (пароли seed-профилей vallheim):

| Логин   | Пароль | Роль     |
|---------|--------|----------|
| yulia   | yulika | директор |
| timur   | timurk | продавец |
| vadim   | vadimk | продавец |
| nastya  | nastyk | продавец |
| arseniy | arsenj | продавец |
| test    | —      | тест из odoo_test (хеш как в исходнике) |

Админ Windows-дампа не менялся: логин `mail`.

**Номенклатура:** 51 товар (VH-001… + тестовые позиции), категория `Vallheim тест`.  
UOM граммы: в odoo_test id=14 → в Windows-дампе id=13.  
Налоги на товары не переносились (в Windows-дампе нет `account_tax`).

## Файлы

- `../win-with-master-data.zip` — бэкап Odoo (`dump.sql` + `filestore` + `manifest.json`) для восстановления на Windows
- этот README

Пересобрать:

```bash
# распаковать исходный Windows zip → dump.sql
python3 scripts/merge_win_dump_from_odoo_test.py \
  --win-dump /path/to/windows/dump.sql \
  --src-dump odoo_test.sql \
  --out /tmp/dump.sql
```
