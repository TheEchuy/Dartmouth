# Порт Native Events на Common Lisp: снимок отрендеренных страниц (стратегия A)

## 0. Статус входных данных и решение по стратегии

### 0.1. Проверенные факты (на 2026-12-02)

| Факт | Подтверждение |
|---|---|
| `legacy/python-site/` присутствует, git не отслеживает | [`.gitignore:2`](.gitignore:2) — `legacy/`; `git`-трекинг отсутствует |
| [`app.py`](legacy/python-site/app.py:1) — Flask, 179 строк, 3 GET-маршрута | прочитан целиком |
| `POST`-обработчиков, БД, аутентификации, фоновых задач нет | [`app.py`](legacy/python-site/app.py:123) — только `@app.route` без `methods` |
| `templates/` и `static/` в `legacy/python-site/` **отсутствуют** | `TEMPLATES_MISSING`, `STATIC_MISSING` |
| Python и Flask установлены | `python.exe` найден; `flask 3.1.3`; `requirements.txt`: `flask>=3.0.0`, `python-dotenv>=1.0.0` |
| `sbcl`, `clj`, `java` не установлены | `where` не нашёл ни одного |
| `docs/context.md` отсутствует | `CONTEXT_MISSING` |
| `native/` в репозитории отсутствует | дерево проекта |
| `deps.versions.edn` в дереве отсутствует | дерево проекта |

### 0.2. Решение

Принята **стратегия A: снимок отрендеренных страниц**. Маршруты Lisp-монолита
отдают байт-в-байт файлы, полученные HTTP-запросом к локально запущенной
Python/Flask-версии. Серверного рендеринга, шаблонизатора и переноса данных
`app.py` в Lisp **нет** — HTML не пересобирается.

Обоснование: данные страниц — константы модуля, а исходная вёрстка (Jinja)
утрачена. Переписывание разметки «по описанию» нарушило бы паритет (раздел 0.3
запрещает). Снимок — единственный способ получить аутентичный HTML без
восстановления шаблонов вручную.

### 0.3. Блокер и что требуется от человека

Python и Flask **запускаются**, но приложение не может отрендерить ни одной
страницы: Jinja не находит `templates/index.html`, `events.html`,
`studio.html`. Снимок прогоном **невозможен до поставки шаблонов**.

От человека требуется положить в `legacy/python-site/` (вне git, локально):

1. `templates/index.html`, `templates/events.html`, `templates/studio.html` —
   ровно те имена, что в [`app.py`](legacy/python-site/app.py:125).
2. `static/` — каталог, на который ссылаются шаблоны через
   `url_for('static', ...)`. Минимально обязательны файлы, на которые есть
   ссылки в данных `app.py` (имена сохраняются):

   | Файл (относительно `static/`) | Источник ссылки |
   |---|---|
   | `images/service-1.jpg` | `HOME_SERVICES`, `PRODUCERS` |
   | `images/service-3.jpg` | `HOME_SERVICES` |
   | `images/project-1.jpg` … `images/project-5.jpg` | `PROJECTS`, `GALLERY` |
   | `images/project-6.png` | `PROJECTS`, `GALLERY` |
   | `images/label-service-1.jpg`, `images/label-service-2.jpg` | `PRODUCERS` |

3. Все прочие ассеты, реально подключаемые шаблонами (CSS, JS, шрифты, favicon).
   Точный перечень определяется в E4 механически: после запуска Flask
   скрипт разбирает отрендеренные страницы и требует наличия **каждого**
   локального URL. Отсутствующий ассет — `SNAPSHOT FAIL` с перечнем, а не
   молчаливый пропуск.

Восстанавливать шаблоны и статику «по описанию из `app.py`» **запрещено** —
это нарушает паритет и делает приёмку недоказуемой.

### 0.4. Что это значит для этапов

- **E3** (скелет монолита) выполним **сейчас**, без шаблонов: маршруты
  реализуются как отдача файлов из каталога снимков; дымовой прогон E3
  использует **фикстуры** (временные HTML с маркером), а не контент сайта.
  Фикстуры — тестовое приспособление, не поставляемый контент; в
  `native/static/pages/` они не коммитятся.
- **E4** (снимок и импорт статики) **заблокирован** до поставки по 0.3.
- **E5** (привязка ресурсов) — механическая сверка: каждый локальный URL из
  снимков имеет файл; каждый файл имеет MIME; внешние URL — только whitelist
  раздела 10.

## 1. Цель

Перенести сайт Native Events с Python/Flask на монолит Common Lisp
(SBCL + Hunchentoot) без изменения HTML-выдачи: Lisp-сервер отдаёт снимки
страниц Python-версии байт-в-байт, вместе со статикой по тем же URL, с
health-эндпоинтом, конфигурируемым портом и воспроизводимой дымовой проверкой.

## 2. Компоненты

### 2.1. Диалекты

- **Common Lisp (SBCL)** — единственный исполняемый диалект этапа: HTTP-сервер,
  маршруты, отдача статики.
- **Clojure — не задействуется.** Namespace-ов задача не добавляет, `src/` не
  меняется. `clj -M:test` остаётся проверкой каркаса и не является проверкой
  порта.
- **PowerShell** — скрипт снятия снимка (владелец E4).
- **Markdown** — документация.

Формы Scheme (`define`, `set!`) и ClojureScript не применяются.

### 2.2. Затрагиваемые namespace-ы и ASDF-системы

| Компонент | Имя | Файл | Владелец |
|---|---|---|---|
| ASDF-система | `ne-media` | `native/ne-media.asd` | coder (E3) |
| CL-пакет (фасад + HTTP) | `ne-media` | `native/package.lisp`, `native/server.lisp` | coder (E3) |
| CL-пакет (дымовой прогон) | `ne-media.smoke` | `native/tests/run.lisp` | coder (E3) |
| CL-запуск | — | `native/run.lisp` | coder (E3) |
| Скрипт снимка | — | `scripts/snapshot-python-site.ps1` | deploy (E4) |
| Статика/снимки | — | `native/static/**` | deploy (E4), сверка — coder (E5) |
| Контракт | — | `docs/tasks/ne-lisp-port.md` | spec (E2) |

Система `ne-media` зависит только от `:hunchentoot` (+ транзитивные
зависимости Quicklisp). От системы каркаса `dartmouth-native` не зависит и её
не заменяет.

### 2.3. Зависимости и версии

- Новая зависимость — `hunchentoot` из Quicklisp. Установка Quicklisp и
  загрузка `hunchentoot` — **точка подтверждения человека** (E3-префлайт).
- Версии не берутся из памяти. Если `deps.versions.edn` будет создан, версия
  Quicklisp-дистрибутива и `hunchentoot` фиксируется там **человеком**.
  Агент файл не создаёт и не правит.
- Правка `deps.edn` не требуется: Clojure-зависимости не добавляются.

## 3. Таблица маршрутов монолита

Порт Python-версии: 3 GET-маршрута. Health добавлен (раздел 6).

| № | Метод | Путь | Назначение | Возвращает | Источник данных | Код |
|---|---|---|---|---|---|---|
| 1 | GET, HEAD | `/` | главная | HTML из снимка | `native/static/pages/index.html` | 200 |
| 2 | GET, HEAD | `/events` | обеспечение событий | HTML из снимка | `native/static/pages/events.html` | 200 |
| 3 | GET, HEAD | `/studio` | студийная работа | HTML из снимка | `native/static/pages/studio.html` | 200 |
| 4 | GET, HEAD | `/health` | готовность | `text/plain; charset=utf-8`, тело `OK` | код сервера | 200 |
| 5 | GET, HEAD | `/static/<path>` | статика Flask-раскладки | файл | `native/static/public/<path>` | 200 |
| 6 | GET, HEAD | `/images/<path>` | статика при литеральных ссылках | файл | `native/static/public/images/<path>` | 200 |
| 7 | GET, HEAD | `/css/<path>` | статика при литеральных ссылках | файл | `native/static/public/css/<path>` | 200 |
| 8 | GET, HEAD | `/js/<path>` | статика при литеральных ссылках | файл | `native/static/public/js/<path>` | 200 |
| 9 | GET, HEAD | любой прочий путь | — | `text/plain; charset=utf-8`, `Not Found` | — | 404 |
| 10 | иной метод на существующий путь | — | — | заголовок `Allow: GET, HEAD` | — | 405 |

Пояснение к 5–8: шаблоны могли строить URL как через `url_for('static', ...)`
(`/static/images/...`), так и литерально (`/images/...`). Поддержаны оба
варианта, чтобы снимок **не переписывался**. Префиксы фиксированы, «корневой»
маппинг произвольных путей в `public/` запрещён (безопасность).

Снимок отсутствует (файл не найден) → код **503**,
`text/plain; charset=utf-8`, тело `Snapshot missing: <slug>` (см. 5.3). Это не
404: 404 зарезервирован за несуществующим URL.

## 4. Дерево файлов монолита

```
native/
  ne-media.asd                     ; ASDF-система, E3
  package.lisp                     ; defpackage ne-media, E3
  server.lisp                      ; маршруты, статика, запуск, E3
  run.lisp                         ; точка входа для sbcl --load, E3
  tests/
    run.lisp                       ; дымовой прогон, пакет ne-media.smoke, E3
  static/
    pages/
      index.html                   ; снимок, E4
      events.html                  ; снимок, E4
      studio.html                  ; снимок, E4
    public/
      images/…                     ; ассеты, E4
      css/…
      js/…
      …                            ; прочие ассеты шаблонов
    snapshot-manifest.txt          ; отчёт E4 (раздел 5.4)
scripts/
  snapshot-python-site.ps1         ; снятие снимка, E4
```

`native/static/pages/` и `native/static/public/` — **разные** корни: страницы
не отдаются как статика, статика не подменяет страницы.

## 5. Структура `native/static/` и контракт снимка

### 5.1. Соглашение по именам

- Слаг страницы = путь без `/`: `/` → `index`, `/events` → `events`,
  `/studio` → `studio`. Файл: `native/static/pages/<slug>.html`.
- Файлы статики сохраняют **исходные имена и относительные пути** из
  `legacy/python-site/static/` без переименований (регистр сохраняется).
- Расширения — только из таблицы MIME раздела 6.2. Новые расширения не
  вводятся; при необходимости ассет конвертируется человеком (E4), а не
  подменяется.

### 5.2. Требования к снимку (E4)

Скрипт `scripts/snapshot-python-site.ps1`:

1. Параметры: `-SnapshotPort` (по умолчанию `5099`), `-SourceDir`
   (по умолчанию `legacy/python-site`), `-TimeoutSec` (по умолчанию `30`).
2. Запускает `python app.py` с `FLASK_HOST=127.0.0.1`, `FLASK_PORT=<SnapshotPort>`,
   `FLASK_DEBUG=0`; ждёт `GET /` → 200 не дольше `-TimeoutSec`.
3. Для каждого слага (`index`, `events`, `studio`) выполняет `GET` и сохраняет
   **тело ответа без изменений** (байты) в `native/static/pages/<slug>.html`.
   Кодировка, переводы строк, порядок атрибутов, литералы Jinja-вывода не
   нормализуются.
4. Собирает все локальные URL из трёх снимков (`src`, `href`, `srcset`) и
   копирует соответствующие файлы из `static/` в `native/static/public/`,
   сохраняя относительный путь. Отсутствующий локальный файл → `SNAPSHOT FAIL:
   missing <url>` и код `1`.
5. Останавливает Flask в любом случае; код `0` и строка `SNAPSHOT OK` при
   успехе, иначе `SNAPSHOT FAIL: <причина>`, код `1`.
6. Внешние URL (не локальные) не скачиваются; проверяются по whitelist
   раздела 10. Нарушение → `SNAPSHOT FAIL: external <url>`, код `1`.

Повторный запуск идемпотентен: каталоги `native/static/pages` и
`native/static/public` перезаписываются целиком.

### 5.3. Поведение сервера при отсутствии снимка

Если `pages/<slug>.html` нет, маршрут 1–3 отвечает 503 с телом
`Snapshot missing: <slug>` (латиница, слаг подставляется). Молчаливая пустая
страница, редирект или 500 запрещены. Так E3 тестируется без контента, а
забытая поставка E4 даёт однозначную диагностику.

### 5.4. `snapshot-manifest.txt`

Текстовый файл, по строке на ассет, формат:

```
<url> <размер-байт> <sha256>
```

Пример: `/static/images/service-1.jpg 48213 9f2c…`. Пути — как в URL снимка.
E5/E6 проверяют: каждая строка указывает на существующий файл, размер и хеш
совпадают.

## 6. Контракт отдачи статики

### 6.1. Правила

- URL-префиксы: `/static/`, `/images/`, `/css/`, `/js/` (раздел 3).
- Вложенные каталоги разрешены: `/static/images/icons/x.svg` →
  `public/images/icons/x.svg` (рекурсивно, сегменты через `/`).
- `%XX`-декодирование выполняется до проверки пути; после декодирования путь
  проверяется на выход из корня.
- Попытка выхода из корня (`..`, обратный слэш, абсолютный путь, NUL) → **404**
  (не 403: не раскрываем существование).
- Запрос каталога (`/static/images/`) → 404; листинга каталогов нет.
- Файлы, начинающиеся с `.` (dotfiles), не отдаются → 404.
- `HEAD` возвращает те же заголовки без тела.

### 6.2. Расширение → MIME

| Расширение | `Content-Type` |
|---|---|
| `.html`, `.htm` | `text/html; charset=utf-8` |
| `.css` | `text/css; charset=utf-8` |
| `.js`, `.mjs` | `application/javascript; charset=utf-8` |
| `.json` | `application/json; charset=utf-8` |
| `.txt` | `text/plain; charset=utf-8` |
| `.xml`, `.svg` | `application/xml; charset=utf-8` (`svg`: `image/svg+xml`) |
| `.png` | `image/png` |
| `.jpg`, `.jpeg` | `image/jpeg` |
| `.gif` | `image/gif` |
| `.webp` | `image/webp` |
| `.ico` | `image/x-icon` |
| `.woff` | `font/woff` |
| `.woff2` | `font/woff2` |
| `.ttf` | `font/ttf` |
| `.otf` | `font/otf` |
| `.mp4` | `video/mp4` |
| `.webm` | `video/webm` |
| `.pdf` | `application/pdf` |
| `.map` | `application/json; charset=utf-8` |

Расширение вне таблицы → **404** (не `application/octet-stream`), чтобы
исключить отдачу исходников (`.lisp`, `.asd`, `.ps1`, `.env`).

## 7. Health-эндпоинт

- `GET /health` и `HEAD /health`.
- Код `200`, `Content-Type: text/plain; charset=utf-8`.
- Тело строго `OK` (2 байта, без перевода строки).
- Не зависит от наличия снимков и статики.

## 8. Порт и переменные окружения

| Переменная | По умолчанию | Смысл |
|---|---|---|
| `NATIVE_EVENTS_PORT` | `5000` | порт прослушивания (как у Flask) |
| `NATIVE_EVENTS_HOST` | `127.0.0.1` | адрес привязки |
| `NATIVE_EVENTS_PAGES_DIR` | `<system>/static/pages/` | каталог снимков страниц |
| `NATIVE_EVENTS_STATIC_DIR` | `<system>/static/public/` | каталог статики |

Правила:

- `NATIVE_EVENTS_HOST` по умолчанию `127.0.0.1`; привязка к `0.0.0.0`
  выполняется только при явном значении переменной. Значение по умолчанию
  в контракте не расширяется.
- Порт занят → сервер не стартует, в stderr печатается `PORT BUSY: <port>`,
  процесс завершается с кодом `1`. Автоматический выбор другого порта запрещён.
- Некорректное значение порта (не целое, вне 1–65535) → `INVALID PORT: <value>`,
  код `1`.
- `NATIVE_EVENTS_PAGES_DIR`/`NATIVE_EVENTS_STATIC_DIR` существуют, но пусты →
  сервер стартует, страницы отвечают 503, `/health` — 200.

## 9. Запуск и дымовая проверка

### 9.1. Запуск

```
sbcl --noinform --non-interactive --load native/run.lisp
```

Сервер печатает в stdout две строки и блокируется:

```
NE-MEDIA PAGES: <абсолютный путь каталога снимков>
NE-MEDIA READY http://127.0.0.1:<port>
```

`NE-MEDIA READY` печатается только после успешного bind. При занятом порте
эта строка не печатается.

### 9.2. Дымовой прогон

```
sbcl --noinform --load native/tests/run.lisp
```

`native/tests/run.lisp` — **создаётся в E3** (в дереве отсутствует). Требования:

1. Запускает сервер на свободном порту `127.0.0.1` с **временным** каталогом
   снимков-фикстур (создаётся самим тестом, содержит три минимальных HTML с
   маркером `SMOKE-FIXTURE` и один `x.css`), затем останавливает его.
2. Проверяет: `/health` → 200/`OK`; `/` `/events` `/studio` → 200 и содержит
   `SMOKE-FIXTURE`; `/css/x.css` → 200 `text/css`; `/nope` → 404;
   `/static/%2e%2e/run.lisp` → 404. Обход пути проверяется **percent-encoded**
   формой: после `%XX`-декодирования (раздел 6.1) путь равен
   `/static/../run.lisp` и обязан дать 404. Литеральный `../` в пути запроса
   не используется: внешние HTTP-фильтры (например, Symantec Endpoint
   Protection) обрывают такую loopback-сессию до ответа сервера, что делает
   дымовой прогон недетерминированным и не проверяет сервер.
3. Путь к `native/static/pages/` в дымовом прогоне **не используется** —
   прогон не зависит от E4.
4. Успех → печатает ровно `SMOKE OK` и код `0`; провал → `SMOKE FAIL: <что>`,
   код `1`. Временный каталог удаляется в любом случае.

### 9.3. Состояние шлюза на текущей машине

`sbcl`, `clj`, `java` не установлены. Оба шлюза
(`clj -M:test`, `sbcl --noinform --load native/tests/run.lisp` → `SMOKE OK`)
**недостижимы до установки окружения** (точка подтверждения человека).
Подменять шлюз ручной проверкой «на глаз» запрещено; E3 завершается с
пометкой «ожидает окружение», а не с фиктивным `PASS`.

## 10. Whitelist внешних URL

В снимках страниц допустимы **только** перечисленные ниже внешние префиксы.
Проверка — по префиксу, а не по полному URL.

| # | Префикс | Назначение | Источник в вёрстке |
|---|---|---|---|
| 1 | `https://www.google.com/maps?` | карта | `MAP_EMBED` из [`app.py`](legacy/python-site/app.py:12), `<iframe src>` |
| 2 | `https://vk.com/` | социальная ссылка | [`social_links.html`](legacy/python-site/templates/social_links.html:1) — `https://vk.com/nativeevents` |
| 3 | `https://t.me/` | социальная ссылка | [`social_links.html`](legacy/python-site/templates/social_links.html:1) — `https://t.me/nativeeventsmoscow` |
| 4 | `http://www.w3.org/2000/svg` | техническое: XML-namespace inline-SVG | атрибут `xmlns` в шаблонах `index.html`, `events.html`, `studio.html` |

Правила:

1. Префикс №1 дополнительно требует полного совпадения базовой части
   `https://www.google.com/maps?q=55.7881024,37.5839889` и параметра
   `output=embed`; произвольные `maps`-URL не разрешены.
2. Префиксы №2 и №3 разрешают **только** эти два конкретных адреса
   (`https://vk.com/nativeevents`, `https://t.me/nativeeventsmoscow`). Иной
   аккаунт/путь — нарушение.
3. Префикс №4 разрешён **исключительно** как значение атрибута `xmlns`
   (`xmlns="http://www.w3.org/2000/svg"`). Любое иное использование
   `www.w3.org` в `href`/`src`/`xlink:href` — нарушение.
4. Механическая проверка: во всех `native/static/pages/*.html` каждое вхождение
   `https?://` обязано начинаться с одного из префиксов таблицы и
   удовлетворять правилам 1–3. Иное — `SNAPSHOT FAIL: external <url>`, код `1`.
5. Расширение списка сверх таблицы — **только** правкой этого раздела режимом
   `spec` по решению человека. Самовольное расширение в E4/E5 запрещено.
6. Прочие внешние ресурсы (`CDN`, `fonts.googleapis.com`, трекеры, аналитика,
   любые `xmlns` кроме W3C SVG) остаются нарушением.

Ссылки `tel:` и `mailto:` внешними URL не считаются и разрешены без ограничений.
Относительные и локальные URL (`/static/...`, `/images/...`, `#anchor`) под
whitelist не попадают.

## 11. Сигнатуры публичных функций

Пакет `ne-media` (фасад), экспорт:

| Функция | Аргументы | Возврат |
|---|---|---|
| `start-server` | `&key (host nil) (port nil) (pages-dir nil) (static-dir nil)` | объект акцептора Hunchentoot; `nil`-аргумент → значение из окружения (раздел 8) |
| `stop-server` | `acceptor` | `t`, если остановлен этим вызовом; `nil`, если уже остановлен; ошибок не сигналит |
| `main` | `&key port` | не возвращает (блокирует); печатает строки 9.1 |
| `health` | нет | строка `"OK"` |
| `snapshot-path` | `(slug string)` | `(values pathname t)` при наличии файла, `(values nil nil)` при отсутствии; `slug` — `"index"`/`"events"`/`"studio"` |
| `render-snapshot` | `(slug string)` | `(values octet-vector pathname)` — байты файла; при отсутствии сигналит `snapshot-missing` |
| `content-type-for` | `(pathname-or-string)` | строка MIME по 6.2; неизвестное расширение → `nil` |
| `resolve-static` | `(url-path string)` | `(values pathname-or-nil safe-p)`; `safe-p=nil` при попытке выхода из корня/каталоге/dotfile |
| `server-port` | `acceptor` | целое — фактический порт |

Условия пакета `ne-media`:

| Условие | Когда |
|---|---|
| `snapshot-missing` | файла `pages/<slug>.html` нет; слот `slug`, `path` |
| `invalid-port` | нечисловой/вне диапазона порт; слот `value` |
| `port-busy` | bind не удался из-за занятого порта; слот `port` |

Пакет `ne-media.smoke` экспортирует только `run-smoke` (аргументов нет;
возврат — `t`/`nil`; печать `SMOKE OK` выполняет `native/tests/run.lisp`).
Внешний код использует только фасад `ne-media`.

## 12. Сценарии «вход → ожидаемый выход»

Проверки HTTP выполняются дымовым прогоном/скриптом E5; проверки функций —
тестами в `native/tests/run.lisp`.

| № | Вход | Ожидаемый выход |
|---|---|---|
| 1 | `GET /health` | 200; `text/plain; charset=utf-8`; тело ровно `OK` |
| 2 | `HEAD /health` | 200; те же заголовки, тела нет |
| 3 | `GET /` при наличии `pages/index.html` | 200; `text/html; charset=utf-8`; тело байт-в-байт равно файлу |
| 4 | `GET /events` | 200; `text/html; charset=utf-8`; тело байт-в-байт равно файлу |
| 5 | `GET /studio` | 200; `text/html; charset=utf-8`; тело байт-в-байт равно файлу |
| 6 | `GET /` при отсутствии `pages/index.html` | 503; `text/plain; charset=utf-8`; тело `Snapshot missing: index` |
| 7 | `GET /static/css/site.css` при наличии файла | 200; `text/css; charset=utf-8`; тело равно файлу |
| 8 | `GET /images/service-1.jpg` при наличии `public/images/service-1.jpg` | 200; `image/jpeg` |
| 9 | `GET /static/img/logo.svg` | 200; `image/svg+xml` |
| 10 | `GET /static/js/app.js` | 200; `Content-Type` начинается с `application/javascript` |
| 11 | `GET /static/fonts/x.woff2` | 200; `font/woff2` |
| 12 | `GET /no-such-path` | 404; `text/plain; charset=utf-8`; тело `Not Found` |
| 13 | `GET /static/images/no-such.jpg` | 404; тело `Not Found` |
| 14 | `GET /static/%2e%2e/run.lisp` (percent-encoded обход) | 404; файл не отдан |
| 15 | `GET /static/images/` (каталог) | 404; листинга нет |
| 16 | `GET /static/.env` | 404 |
| 17 | `GET /static/file.xyz` (расширение вне таблицы) | 404 |
| 18 | `POST /` | 405; заголовок `Allow` содержит `GET` и `HEAD` |
| 19 | `snapshot-path "index"` при отсутствии файла | `(values nil nil)`, без ошибки |
| 20 | `render-snapshot "events"` при отсутствии файла | сигнал `ne-media:snapshot-missing`, слот `slug` = `"events"` |
| 21 | `content-type-for "a.JPG"` | `image/jpeg` (регистр расширения не важен) |
| 22 | `content-type-for "a.lisp"` | `nil` (MIME не назначен) |
| 23 | `resolve-static "/static/../../etc/passwd"` | `(values nil nil)` |
| 24 | `start-server` с занятым портом | сигнал `ne-media:port-busy`; порт не захвачен |
| 25 | `NATIVE_EVENTS_PORT=abc` | `INVALID PORT: abc` в stderr, код 1 |
| 26 | `stop-server` дважды подряд | первый `t`, второй `nil` |
| 27 | `sbcl --noinform --load native/tests/run.lisp` | печать `SMOKE OK`, код 0 |
| 28 | `scripts/snapshot-python-site.ps1` без `templates/` | Flask отвечает 500/ошибкой; скрипт печатает `SNAPSHOT FAIL:` и код 1, снимки не созданы |

## 13. Критерии приёмки

Владелец в скобках; «PASS» — проверяемо командой, а не мнением.

| № | Критерий | Владелец |
|---|---|---|
| A1 | `native/ne-media.asd` существует; `asdf:load-system :ne-media` под SBCL без ошибок | coder (E3) |
| A2 | `native/tests/run.lisp` существует, печатает `SMOKE OK`, код 0 | coder (E3) |
| A3 | `sbcl --noinform --non-interactive --load native/run.lisp` печатает `NE-MEDIA READY http://127.0.0.1:<port>` | coder (E3) |
| A4 | Маршруты `/`, `/events`, `/studio` отдают байты файлов снимка (сценарии 3–5); сравнение по `sha256` | deploy (E4) |
| A5 | Каждый локальный URL из трёх снимков имеет файл под `public/`; `snapshot-manifest.txt` полон и хеши совпадают | coder (E5) |
| A6 | Ни один снимок не содержит внешнего URL вне таблицы префиксов раздела 10; правила 1–3 (точные адреса, `xmlns` только как атрибут) выполнены | coder (E5) |
| A7 | `/health` → 200 `OK` (сценарий 1) | coder (E3) |
| A8 | MIME соответствует таблице 6.2 для всех расширений из `public/` (сценарии 7–11) | coder (E5) |
| A9 | 404 для несуществующего файла, обхода пути, каталога, dotfile, неизвестного расширения (сценарии 12–17) | coder (E3/E5) |
| A10 | `POST` → 405 с `Allow: GET, HEAD` (сценарий 18) | coder (E3) |
| A11 | Порт: `NATIVE_EVENTS_PORT`, по умолчанию `5000`; занятый порт → `PORT BUSY: <port>`, код 1; отката на другой порт нет | coder (E3) |
| A12 | Bind по умолчанию `127.0.0.1`, `0.0.0.0` только по явной переменной | coder (E3) |
| A13 | Снимок создаётся скриптом E4 без ручных правок HTML; повтор идемпотентен | deploy (E4) |
| A14 | Шлюзы `clj -M:test` (код 0) и `sbcl … native/tests/run.lisp` (`SMOKE OK`) зелёные **после установки окружения**; до установки — статус «ожидает окружение», без подмены | человек/coder |
| A15 | `git status --porcelain` показывает только файлы из дерева раздела 4 (плюс `docs/`), без `legacy/` | git (E7) |

Красный A1–A13 возвращает задачу в E3 или E4 по принадлежности; A5–A6, A8 —
в E5. Расширять `fileRegex` ради ассетов нельзя: допустимые расширения
ограничены таблицей MIME, а права — `.roomodes` (правит человек).

## 14. Отклонения от Python-версии

| № | Отклонение | Причина |
|---|---|---|
| 1 | Добавлен `GET /health` | нужна детерминированная готовность для дымового прогона; в Flask-версии аналога нет |
| 2 | HTML не рендерится, а отдаётся снимком | исходных шаблонов нет; восстанавливать «по описанию» запрещено |
| 3 | `FLASK_DEBUG`/автоперезагрузка не переносятся | монолит запускается одним процессом и не перезагружается сам |
| 4 | `SECRET_KEY`, сессии, `SECRET_KEY`-окружение не переносятся | в `app.py` не используются: аутентификации и сессий нет |
| 5 | Маршруты `/label`, `/rental`, `/services`, `/techstaff` из `readme.txt` не переносятся | в [`app.py`](legacy/python-site/app.py:123) отсутствуют — устаревшая документация |
| 6 | Порт `5000` сохранён, но переопределяется `NATIVE_EVENTS_PORT` | управляемость и сравнимость с Flask |
| 7 | `MAP_EMBED` остаётся статической строкой в снимке; серверных вызовов карты нет | в Python-версии их тоже нет |
| 8 | `native/tests/run.lisp` создаётся в E3 (в дереве отсутствовал) | прежний «каркасный» прогон физически отсутствует; шлюз A14 описан честно |

## 15. Вне объёма задачи

- Восстановление или переписывание шаблонов и вёрстки; любой редизайн.
- Перенос Python-кода как рабочего кода; Jinja-шаблонизатор в Lisp.
- Перенос констант `app.py` в Lisp (не нужен: HTML приходит снимком).
- POST-формы и их обработка; API/JSON; аутентификация; сессии.
- База данных и любое состояние.
- Внешние интеграции (карта, почта, платежи), скачивание CDN в рантайме.
- Reverse-proxy, TLS, деплой на ВМ и домен.
- PWA, Service Worker.
- Сборка бинаря (`save-lisp-and-die`, GraalVM), оптимизации.
- Правки `.roomodes`, `.roo/**`, `deps.edn`, `deps.versions.edn`.
- Создание/правка `legacy/python-site/**` (поставка шаблонов — человек).
- Clojure-код и Clojure-тесты, кроме существующего каркасного прогона.

## 16. Открытые вопросы человеку

1. **Поставка `templates/` и `static/`** в `legacy/python-site/` (раздел 0.3) —
   без неё E4 не выполним. Ожидаемый ответ: подтверждение факта поставки или
   решение о судьбе этапа.
2. **Окружение:** разрешение установить SBCL, Quicklisp и `hunchentoot`
   (точка подтверждения человека). Без него шлюзы A14 недостижимы.
3. **`deps.versions.edn`:** файл отсутствует. Нужно ли его создавать и кто
   фиксирует версию Quicklisp-дистрибутива/`hunchentoot` — человек или
   отдельный этап `/stack`.
4. **Формат шаблонов:** если `url_for('static', ...)` используется не везде,
   подтвердить допустимость дублирующих префиксов `/images/`, `/css/`, `/js/`
   (раздел 3, маршруты 6–8) как постоянного решения.
5. **`http://www.w3.org/…` в `xmlns`** — **закрыт 2026-12-08.** Решение
   человека: считать техническим исключением. Раздел 10, правило 3 и префикс
   №4: `xmlns="http://www.w3.org/2000/svg"` разрешён как атрибут, в прочих
   местах — нарушение.
6. **Внешние соцссылки** — **закрыт 2026-12-08.** Решение человека: в
   whitelist раздела 10 добавлены `https://vk.com/nativeevents` (префикс №2) и
   `https://t.me/nativeeventsmoscow` (префикс №3), только эти два адреса.
7. **Политика PowerShell `AllSigned`:** штатный запуск
   [`scripts/snapshot-python-site.ps1`](scripts/snapshot-python-site.ps1:1) через
   `-File` требует подписи скрипта; текущий обход — `[scriptblock]::Create`.
   Нужно решение: подписать скрипт, разрешить обход как штатный приём или
   изменить политику машины. До решения E4 воспроизводим только обходом.
8. **Порядок публикации при `SNAPSHOT FAIL`:** сейчас публикация в
   `native/static/**` не выполняется вовсе (атомарность). Подтвердить, что это
   ожидаемое поведение, или разрешить публиковать валидные тела страниц при
   внешних-URL-нарушениях.
9. **Неиспользуемые изображения поставки** (`label-*.png/jpg`,
   `label-service-3.jpeg`, `label-service-4.webp` и др.): копируются в
   `legacy/python-site/static/`, но в `native/static/public/` попадают только
   реально подключённые URL. Подтвердить, что неиспользуемые файлы не обязаны
   попадать в поставку.
