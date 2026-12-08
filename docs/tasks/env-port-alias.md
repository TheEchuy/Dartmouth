# Переменная порта: `PORT` основной, `NATIVE_EVENTS_PORT` — устаревший алиас

## Цель

Сделать `PORT` основным именем переменной окружения для порта монолита
`ne-media`, сохранив `NATIVE_EVENTS_PORT` как обратно совместимый устаревший
алиас с явной диагностикой устаревания. Поведение разрешения порта должно быть
однозначным и проверяемым, чтобы сервер и дымовой прогон не зависели от
неоговорённого порядка приоритетов.

## Компоненты

- Clojure: **не затрагивается**. Namespace `dartmouth.app` уже читает `PORT`
  ([`docs/tasks/mvp-cycle.md`](docs/tasks/mvp-cycle.md:208)); изменения в `src/`
  и Clojure-тестах не входят в задачу.
- Common Lisp:
  - ASDF-система `ne-media` ([`native/ne-media.asd`](native/ne-media.asd:1)).
  - Пакет `ne-media`: [`native/package.lisp`](native/package.lisp:3),
    [`native/server.lisp`](native/server.lisp:1), [`native/run.lisp`](native/run.lisp:1).
  - Пакет `ne-media.smoke`: [`native/tests/run.lisp`](native/tests/run.lisp:19).
- Прочее: документация в `docs/`.

`NATIVE_EVENTS_HOST`, `NATIVE_EVENTS_PAGES_DIR`, `NATIVE_EVENTS_STATIC_DIR`
**не переименовываются** и не получают алиасов: задача касается только порта.

## Сигнатуры

Публичный API пакета `ne-media` не расширяется. Меняется только разрешение
порта внутри существующих точек входа.

| Функция | Аргументы | Возврат |
|---|---|---|
| `ne-media:start-server` | `&key (host nil) (port nil) (pages-dir nil) (static-dir nil)` | акцептор Hunchentoot; при `port=nil` порт берётся по правилам ниже |
| `ne-media:main` | `&key port` | не возвращает; при `port=nil` порт берётся по тем же правилам |
| `ne-media::configured-port` | `&optional explicit-port` | целое `1..65535`; при недопустимом значении сигналит `ne-media:invalid-port` |

`configured-port` — внутренняя (не экспортируемая) функция пакета `ne-media`.
Её имя зафиксировано контрактом, чтобы 🧪 Тестер проверял приоритеты без
привязки к реализации HTTP-сервера.

### Правила разрешения порта (единственный допустимый порядок)

1. Явный аргумент `explicit-port` (`:port` в `start-server`/`main`), если он
   не `nil`.
2. Переменная окружения `PORT`, если она задана и непуста.
3. Переменная окружения `NATIVE_EVENTS_PORT`, если она задана и непуста
   (устаревший алиас; при использовании печатается предупреждение, п. 4).
4. Иначе — строка `"5000"`.

Дополнительные требования:

- Пустая строка (`""`) для `PORT` и `NATIVE_EVENTS_PORT` считается
  **отсутствующей** переменной; переход к следующему уровню приоритета.
- Значение разбирается существующей функцией `parse-port`: допускается только
  целое `1..65535`; иначе сигнал `ne-media:invalid-port` (при запуске через
  `main`/`run.lisp` — сообщение `INVALID PORT: <value>` в stderr и код `1`).
- Если заданы обе переменные, побеждает `PORT`; `NATIVE_EVENTS_PORT` при этом
  **не читается и не проверяется** (его некорректное значение не должно ломать
  запуск).
- При разрешении порта из `NATIVE_EVENTS_PORT` (то есть `PORT` не задан или
  пуст) в `*error-output*` печатается ровно одна строка:
  `DEPRECATED ENV: NATIVE_EVENTS_PORT (use PORT)`.
  В stdout ничего не печатается; формат строк `NE-MEDIA READY` не меняется.
  Повторные вызовы `configured-port` могут печатать строку повторно —
  дедупликация не требуется.
- При использовании `PORT` или явного аргумента предупреждение не печатается.

## Сценарии «вход → ожидаемый выход»

Переменные окружения задаются в тесте через `(setf (uiop:getenv "...") "...")`;
отсутствие — `(setf (uiop:getenv "...") nil)` или удаление переменной.
Проверки `start-server`/`main` выполняются на свободном порту, полученном
тестом.

| № | Вход | Ожидаемый выход |
|---|---|---|
| 1 | `PORT` не задан, алиас не задан | `configured-port` → `5000` |
| 2 | `PORT="6001"` | `configured-port` → `6001`; предупреждения в stderr нет |
| 3 | `PORT` не задан, `NATIVE_EVENTS_PORT="6002"` | `configured-port` → `6002`; в stderr строка `DEPRECATED ENV: NATIVE_EVENTS_PORT (use PORT)` |
| 4 | `PORT="6003"`, `NATIVE_EVENTS_PORT="6004"` | `configured-port` → `6003`; предупреждения нет |
| 5 | `PORT="abc"`, `NATIVE_EVENTS_PORT="6005"` | сигнал `ne-media:invalid-port` со значением `"abc"` (алиас не спасает) |
| 6 | `PORT="6006"`, `NATIVE_EVENTS_PORT="abc"` | `configured-port` → `6006`, без ошибки и без предупреждения |
| 7 | `PORT=""`, `NATIVE_EVENTS_PORT="6007"` | `configured-port` → `6007` + предупреждение об устаревшем алиасе |
| 8 | `PORT=""`, `NATIVE_EVENTS_PORT=""` | `configured-port` → `5000` |
| 9 | `PORT` не задан, алиас не задан, `configured-port 6008` | `6008` |
| 10 | `PORT="6009"`, `configured-port 6010` | `6010` (явный аргумент выше переменной) |
| 11 | `PORT="0"` или `PORT="70000"` | сигнал `ne-media:invalid-port` |
| 12 | `PORT` указывает на свободный порт; `start-server` без `:port` | акцептор слушает именно `PORT`; `ne-media:server-port` равен ему |
| 13 | `NATIVE_EVENTS_PORT` указывает на свободный порт; `start-server` без `:port` | акцептор слушает алиас; в stderr предупреждение |
| 14 | `PORT="abc"`; запуск `sbcl --noinform --non-interactive --load native/run.lisp` | stderr содержит `INVALID PORT: abc`, код процесса `1`, сервер не стартует |
| 15 | `PORT` не задан, `NATIVE_EVENTS_PORT="abc"`; запуск через `native/run.lisp` | stderr содержит предупреждение об алиасе и `INVALID PORT: abc`, код `1` |
| 16 | `PORT="6011"`, `run.lisp` | stdout содержит `NE-MEDIA READY http://127.0.0.1:6011`, предупреждения нет |
| 17 | `sbcl --noinform --load native/tests/run.lisp` | `SMOKE OK`, код `0` (регресс шлюза) |
| 18 | `clj -M:test` | код `0` (регресс каркаса; Clojure не менялся) |

## Критерии приёмки

1. `ne-media::configured-port` реализует порядок приоритетов и правила
   пустых значений из раздела «Сигнатуры»; проверяются сценарии 1–11.
2. `start-server` и `main` при `port=nil` используют `configured-port`, а при
   явном `port` — переданное значение (сценарии 9–13).
3. При разрешении из `NATIVE_EVENTS_PORT` в stderr печатается ровно строка
   `DEPRECATED ENV: NATIVE_EVENTS_PORT (use PORT)`; stdout при этом не меняется
   (сценарии 3, 13, 15).
4. При заданном `PORT` алиас не читается: некорректный `NATIVE_EVENTS_PORT`
   не влияет на запуск (сценарий 6).
5. Диагностика `INVALID PORT: <value>`, коды процесса и строка
   `NE-MEDIA READY http://127.0.0.1:<port>` сохраняются (сценарии 14–16).
6. `asdf:load-system :ne-media` под SBCL без ошибок и предупреждений компиляции
   о неопределённых функциях/переменных.
7. Шлюзы зелёные: `clj -M:test` — код `0`;
   `sbcl --noinform --load native/tests/run.lisp` печатает `SMOKE OK`, код `0`.
8. Дымовой прогон [`native/tests/run.lisp`](native/tests/run.lisp:99) дополнен
   проверками сценариев 1–7 (приоритет, пустые значения, предупреждение);
   фикстурные HTTP-проверки не удаляются.
9. `NATIVE_EVENTS_HOST`, `NATIVE_EVENTS_PAGES_DIR`, `NATIVE_EVENTS_STATIC_DIR`
   работают как раньше; их поведение и значения по умолчанию не изменены.
10. `git status --porcelain` после задачи содержит только изменённые файлы
    из перечня правок ниже (плюс этот контракт).

## Перечень правок по владельцам

| Файл | Что меняется | Режим-владелец |
|---|---|---|
| [`native/server.lisp`](native/server.lisp:256) | заменить `(or (env "PORT") (env "NATIVE_EVENTS_PORT") "5000")` на `configured-port`; добавить `configured-port` с приоритетами и предупреждением | 💻 Кодер |
| [`native/tests/run.lisp`](native/tests/run.lisp:99) | добавить проверки сценариев 1–7 | 🧪 Тестер |
| `docs/tasks/env-port-alias.md` | этот контракт | 📐 Аналитик |

Пакеты и ASDF-система не меняются: новых файлов `ne-media` не требуется,
`defpackage` и `ne-media.asd` остаются без правок.

## Вне объёма задачи

- Переименование `NATIVE_EVENTS_HOST`, `NATIVE_EVENTS_PAGES_DIR`,
  `NATIVE_EVENTS_STATIC_DIR` и введение для них алиасов.
- Удаление поддержки `NATIVE_EVENTS_PORT` (алиас сохраняется бессрочно в этой
  задаче); изменение значения по умолчанию `5000`.
- Любые изменения Clojure-кода, `src/`, `test/`, `deps.edn`,
  `deps.versions.edn`.
- Правки [`docs/tasks/ne-lisp-port.md`](docs/tasks/ne-lisp-port.md:278):
  раздел 8 этого файла считается уточнённым настоящим контрактом; правка
  старого контракта — отдельная задача.
- Правки [`docs/tasks/native-events-mvp.md`](docs/tasks/native-events-mvp.md:146)
  и [`docs/tasks/mvp-cycle.md`](docs/tasks/mvp-cycle.md:208): исторические
  контракты не переписываются.
- Изменение формата строк запуска, логики bind, health, маршрутов, статики,
  дымового прогона сверх добавленных проверок.
- Сборка бинаря, деплой, `.roomodes`/`.roo/**`.
