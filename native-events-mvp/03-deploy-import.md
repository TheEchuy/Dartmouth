# Этап 03 — адресат: `deploy`, контур A, ветка `task/native-events-mvp`

## Задача

Создать скрипт импорта статики из Python-версии сайта в монолит, выполнить
первый импорт и зарегистрировать импорт как задачу VS Code.

Выполнять **после** этапа 02: контракт `docs/tasks/native-events-mvp.md` должен
существовать и содержать раздел импорта статики.

## Входные артефакты

- `docs/tasks/native-events-mvp.md` — читать до начала работы;
- исходники Python-версии (`legacy/python-site/` или путь из контракта);
- текущий `native/static/` (может содержать плейсхолдеры);
- `.vscode/tasks.json`.

## Границы объёма

`scripts/**`, `.vscode/tasks.json`, `native/static/**` как приёмник копирования.
Код `.lisp`/`.asd`, шаблоны и CSS не правишь — это этап 04.

## Пошаговые требования

### ШАГ 0. Префлайт

```powershell
Test-Path 'docs/tasks/native-events-mvp.md'
Test-Path 'legacy/python-site'
Test-Path 'native/static'
Get-ChildItem 'legacy/python-site' -Directory | Select-Object -ExpandProperty Name
```

Контракта нет — **ОСТАНОВИСЬ**: без него не определить источник статики.
Исходников нет — скрипт создать можно, запускать импорт нельзя.

Определи каталог статики по контракту. Если кандидатов несколько — перечисли
их и запроси подтверждение человека, какой брать.

### ШАГ 1. Написать `scripts/import-static.ps1`

Требования:
- `[CmdletBinding(SupportsShouldProcess=$true)]`;
- параметры: `-Source` (обязательный), `-Destination` (по умолчанию
  `native/static`), `-Purge` (по умолчанию выключен);
- проверка существования `-Source`, иначе `throw` с понятным текстом;
- рекурсивное копирование с сохранением относительной структуры;
- исключения: `.git`, `__pycache__`, `venv`, `.venv`, `node_modules`, `*.pyc`,
  `.DS_Store`;
- удаление в приёмнике только при явном `-Purge`;
- по завершении: число файлов в источнике и приёмнике, суммарный объём, список
  пропущенных по исключениям;
- расхождение количества — `Write-Warning` и ненулевой код возврата;
- корректная обработка имён с пробелами и не-ASCII символами, файлов нулевого
  размера.

### ШАГ 2. Прогон в режиме `-WhatIf`

```powershell
powershell -ExecutionPolicy Bypass -File scripts/import-static.ps1 -Source <путь> -WhatIf
```

**ОСТАНОВИСЬ.** Покажи список файлов к копированию и итоговые счётчики.
Запроси подтверждение на реальный импорт.

### ШАГ 3. Импорт

```powershell
powershell -ExecutionPolicy Bypass -File scripts/import-static.ps1 -Source <путь>
```

Покажи отчёт скрипта целиком.

### ШАГ 4. Санитарная проверка приёмника

```powershell
Get-ChildItem 'native/static' -Recurse -File | Measure-Object -Property Length -Sum
Get-ChildItem 'native/static' -Recurse -File | Group-Object Extension | Sort-Object Count -Descending
Get-ChildItem 'native/static' -Recurse -File | Where-Object { $_.Length -eq 0 } | Select-Object FullName
```

Покажи число файлов, объём, распределение по расширениям, список пустых файлов,
список файлов крупнее 5 МБ.

Сверь число файлов с источником:

```powershell
(Get-ChildItem '<SRC>' -Recurse -File).Count
(Get-ChildItem 'native/static' -Recurse -File).Count
```

Расхождение — **ОСТАНОВИСЬ** и разбери причину до продолжения.

### ШАГ 5. Задача в `.vscode/tasks.json`

Добавь задачу `Импорт статики` с командой скрипта. Существующие задачи не
удаляй и не переписывай. Проверь, что JSON остался валидным:

```powershell
Get-Content '.vscode/tasks.json' -Raw | ConvertFrom-Json | Out-Null; "tasks.json: OK"
```

## Критерии готовности

- `scripts/import-static.ps1` создан, поддерживает `-WhatIf` и `-Purge`;
- импорт выполнен, число файлов источник = приёмник;
- пустых файлов нет;
- задача `Импорт статики` присутствует в `tasks.json`, JSON валиден;
- отчёт: скопировано файлов, объём, что исключено, что крупнее 5 МБ.

## Запреты

- Не удалять и не перезаписывать файлы в `native/static/` без подтверждения.
- Не править `.lisp`, `.asd`, шаблоны и CSS.
- Не править `.roomodes` и `.roo/**`.
- Не устанавливать пакеты и не менять версии.
- Не коммитить — фиксацию выполняет этап 06.
