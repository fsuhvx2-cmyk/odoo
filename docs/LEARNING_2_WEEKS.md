# Блок: 2 недели (Odoo + Docker/Postgres)

Учебный план на ~2 недели (1–2 ч/день) + шпаргалка: как запускают Postgres в Docker.

---

## Курсы (русский)

| Приоритет | Курс | Ссылка | Объём | Когда |
|-----------|------|--------|-------|--------|
| 1 | **Дорожная карта внедрения Odoo** (М. Скворцов) | YouTube: [вводный урок](https://www.youtube.com/watch?v=O-lrC6-8KzA) · полный: [howto.inf-centre.ru](https://howto.inf-centre.ru/slides/dorozhnaia-karta-vnedreniia-odoo-3) / [rudoo.ru](https://rudoo.ru/slides/odoo-2) | ~3 ч, 19 уроков | Неделя 1–2 |
| 2 | **Базовые процессы** (закупка → продажа → оплата) | [howto.inf-centre.ru](https://howto.inf-centre.ru/slides/bazovye-protsessy-v-odoo-1) | ~1 ч 20 мин | Неделя 1 |
| 3 | **88 типовых операций** (кейсы) | [каталог курсов ИЦП](https://howto.inf-centre.ru/slides) | ~6 ч (брать выборочно) | Неделя 2 |
| опц. | **7 уроков разработки** (Python) | [howto…](https://howto.inf-centre.ru/slides/legendarnyi-kurs-7-urokov-razrabotki-pod-odoo-2) | ~5 ч | если нужен код |

Канал YouTube: «Уроки внедрения Odoo в России» / Михаил Скворцов.

### План по дням

**Неделя 1 — контур бизнеса**  
Контакты → продукты → продажа → закупка → оплаты (уроки ~3–10 дорожной карты + «Базовые процессы»). Каждый урок сразу повторять на локальном стенде: http://127.0.0.1:8069 (`admin` / `admin`).

**Неделя 2 — склад**  
Складские маршруты (финал дорожной карты) + 10–15 кейсов из «88 операций» (приёмка / отгрузка / перемещения). Параллельно — сценарий «выезд / дегустация» в модуле `vallheim`.

> UI в роликах может быть старше Odoo 18 — логика модулей та же; ориентир — практика в своей базе.

---

## Postgres в Docker: способы запуска и общая схема

Официальный образ: [`postgres` на Docker Hub](https://hub.docker.com/_/postgres).  
Суть одна: **процесс PostgreSQL внутри контейнера** + **данные на диске** (volume) + **сеть**, по которой к нему ходят другие сервисы (Odoo, `psql`, Adminer).

```text
┌──────────────── host (твой ПК) ─────────────────┐
│                                                 │
│   docker run / compose                          │
│        │                                        │
│        ▼                                        │
│   ┌──────────── container: db ────────────┐     │
│   │  postgres (порт 5432 внутри)          │     │
│   │  env: POSTGRES_PASSWORD, USER, DB…    │     │
│   │  PGDATA → /var/lib/postgresql/...     │     │
│   └───────────┬──────────────▲────────────┘     │
│               │              │                  │
│          volume           network               │
│     (данные навсегда)   (имя хоста: db)         │
│               │              │                  │
│               │         ┌────┴────┐             │
│               │         │ adminer │ :8080       │
│               │         │  odoo   │ :8069       │
│               │         │  psql   │ one-shot    │
│               │         └─────────┘             │
└─────────────────────────────────────────────────┘
```

На **этом** стенде Odoo (`~/projects/odoo`) Postgres сейчас **не в Docker**, а через `pg_ctl` в `~/.local/share/odoo-pg/` — см. `start.sh`. Ниже — как делают то же самое контейнером (и как это выглядит рядом с compose).

### Способ 1: один контейнер — `docker run`

Минимум: поднять сервер БД в фоне.

```bash
docker run --name some-postgres \
  -e POSTGRES_PASSWORD=mysecretpassword \
  -d postgres
```

| Флаг / кусок | Зачем |
|--------------|--------|
| `--name some-postgres` | Имя контейнера (к нему подключаются другие) |
| `-e POSTGRES_PASSWORD=…` | **Обязательно** при первом старте с пустым data dir — пароль суперпользователя |
| `-d` | Detached — в фоне |
| `postgres` | Образ (тег по умолчанию = latest; лучше `postgres:16`) |

При **первом** запуске с пустым каталогом данных entrypoint делает `initdb`: создаёт пользователя (`POSTGRES_USER` или `postgres`) и БД (`POSTGRES_DB` или имя пользователя). Повторный старт с уже заполненным volume **не** пересоздаёт пользователей и **не** гоняет init-скрипты.

Подключение с хоста обычно так: проброс порта `-p 5432:5432`, затем `psql -h 127.0.0.1 -U postgres`.

### Способ 2: одноразовый клиент в сети — `docker run … psql`

Контейнер БД уже есть. Второй контейнер — только клиент `psql`, в той же Docker-сети:

```bash
docker run -it --rm --network some-network \
  postgres psql -h some-postgres -U postgres
```

```text
  [some-postgres]  ←──сеть──  [временный postgres+psql]
   сервер :5432                 клиент, потом --rm удаляется
```

- `-it` — интерактивный терминал  
- `--rm` — удалить контейнер после выхода  
- `--network` — общая сеть, хост БД = имя контейнера (`some-postgres`)

### Способ 3: несколько сервисов — `docker compose`

Один файл = несколько контейнеров + сеть + (часто) volumes. Пример с Hub:

```yaml
services:
  db:
    image: postgres
    restart: always
    shm_size: 128mb
    environment:
      POSTGRES_PASSWORD: example
    # volumes:
    #   - pgdata:/var/lib/postgresql/data   # 17 и ниже
    #   - pgdata:/var/lib/postgresql        # 18+ (см. ниже)

  adminer:
    image: adminer
    restart: always
    ports:
      - 8080:8080
```

```bash
docker compose up -d
# UI Adminer: http://localhost:8080
# сервер БД для Adminer: host = db, user/pass из env
```

```text
compose.yaml
    ├── service db      → контейнер postgres
    ├── service adminer → UI на :8080 → говорит с host «db»
    └── (авто) network  → имена сервисов = DNS внутри сети
```

`shm_size: 128mb` — shared memory для Postgres под compose (иначе бывают странные падения на больших запросах).

### Сравнение трёх способов

| | `docker run` (сервер) | `docker run` + `psql` | `compose` |
|--|----------------------|------------------------|-----------|
| Когда | Быстро «поднять БД» | Разовый запрос / отладка | Постоянный стенд (БД + UI + app) |
| Сеть | Нужно самому `--network` / `-p` | Та же сеть, что у БД | Сеть из коробки |
| Несколько сервисов | Много ручных команд | — | Один `up` |
| Прод / команда | Редко | Нет | Обычно да |

---

## Переменные окружения (только при пустом data dir)

| Переменная | Смысл |
|------------|--------|
| `POSTGRES_PASSWORD` | Пароль суперпользователя (**обязательна**, если не `trust`) |
| `POSTGRES_USER` | Суперюзер + БД с тем же именем (по умолчанию `postgres`) |
| `POSTGRES_DB` | Имя стартовой БД (иначе = `POSTGRES_USER`) |
| `POSTGRES_HOST_AUTH_METHOD` | Метод в `pg_hba` для host (по умолч. scram-sha-256); `trust` = без пароля, небезопасно |
| `PGDATA` | Каталог данных внутри контейнера |
| `*_FILE` | То же значение читать из файла (Docker secrets), напр. `POSTGRES_PASSWORD_FILE` |

**Важно:** эти Docker-переменные действуют только если каталог данных **пустой**. Уже инициализированная БД при рестарте их игнорирует.

### Где жить данным (volume)

- **Postgres ≤17:** монтировать в `/var/lib/postgresql/data`  
- **Postgres ≥18:** volume на `/var/lib/postgresql`, внутри путь вида `/var/lib/postgresql/18/docker`

Без именованного volume данные уедут в анонимный volume и при пересоздании контейнера «пропадут» с точки зрения пользователя.

### Init-скрипты

В образ кладут (или монтируют) файлы в `/docker-entrypoint-initdb.d/`:

- `*.sql` / `*.sql.gz` — выполняются  
- `*.sh` — исполняемые запускаются, остальные `source`

Тоже **только при первом init**. Если скрипт упал и оркестратор перезапустил контейнер с уже непустым data — скрипты больше не пойдут.

### Конфиг сервера

1. Свой `postgresql.conf` через `-v …:/etc/postgresql/postgresql.conf` и `-c 'config_file=…'` (нужен `listen_addresses = '*'`).  
2. Или флаги прямо в `docker run`: `postgres -c shared_buffers=256MB -c max_connections=200`.

---

## Как это стыкуется с нашим Odoo

| Сейчас (`start.sh`) | Типичный Docker-вариант |
|---------------------|-------------------------|
| `pg_ctl` + данные в `~/.local/share/odoo-pg/` | `services.db` image `postgres` + volume |
| Odoo с хоста Nix → `127.0.0.1:5432` | Odoo в compose с `db_host=db` **или** Postgres с `-p 5432:5432`, Odoo с хоста как сейчас |
| Один процесс, без сети Docker | Сеть compose: имя хоста БД = имя сервиса |

Для учёбы достаточно текущего `./start.sh up`. Docker полезен, когда нужна воспроизводимая связка «БД + Adminer + приложение» одной командой.
