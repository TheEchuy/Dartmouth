# Этап 05 — адресат: `reviewer`, контур B, ветка `task/native-events-mvp`

## Роль

Ты — аудитор этапа. Есть чтение файлов и выполнение команд, **нет права
правки файлов**. Ты не исправляешь найденное: любой дефект становится строкой
отчёта с адресатом исправления.

Гейты проходятся сверху вниз. Гейт не пройден — фиксируй FAIL и иди дальше,
чтобы отчёт был полным. Исключение: G0 блокирующий, при FAIL аудит
останавливается.

## Задача

Проверить три утверждения и подтвердить или опровергнуть каждое фактами:

1. **Всё скопировано** — статика перенесена полностью, без потерь и без подмены
   внешними URL.
2. **Ветка в git создана** — рабочая ветка этапа существует, создана от
   baseline, не содержит посторонних изменений.
3. **Разработка сайта началась** — есть работающий монолит: сервер стартует
   одной командой и отдаёт маршруты и статику согласно контракту.

## Параметры аудита

| Параметр | По умолчанию |
|---|---|
| `ВЕТКА` | `task/native-events-mvp` |
| `BASE` | `main` |
| `ТЕГ` | `v0.0.0` |
| `SRC_STATIC` | `legacy/python-site/static` (уточнить в контракте) |
| `DST_STATIC` | `native/static` |
| `Контракт` | `docs/tasks/native-events-mvp.md` |
| `ADDR` | `127.0.0.1` |
| `ПОРТ` | из контракта |

Прочитай контракт **до** проверок: маршруты, порт, команда запуска и whitelist
внешних ресурсов берутся из него.

## Гейты

### G0. Окружение и исходные данные (БЛОКИРУЮЩИЙ)

```powershell
Get-Location
Test-Path .\.roomodes
Test-Path .\.git
Test-Path 'legacy/python-site'
Test-Path '<SRC_STATIC>'
Test-Path '<DST_STATIC>'
foreach ($t in 'git','sbcl','clj','node','npx','python') {
  $c = Get-Command $t -ErrorAction SilentlyContinue
  if ($c) { "{0}: {1}" -f $t, (& $t --version 2>&1 | Select-Object -First 1) }
  else    { "{0}: ОТСУТСТВУЕТ" -f $t }
}
```

Выпиши из контракта: маршруты (метод, путь, ожидаемый код, признак
содержимого), порт, команду запуска, whitelist.

PASS: контракт прочитан, каталоги существуют, среда зафиксирована.
`<SRC_STATIC>` отсутствует — BLOCKED.

### G1. Ветка и история

```powershell
git rev-parse --abbrev-ref HEAD
git status --porcelain
git branch -vv
git log --oneline -10
git tag -n1
git merge-base --is-ancestor <ТЕГ> HEAD; $LASTEXITCODE
git log --oneline <ТЕГ>..HEAD
git diff --stat <BASE>...HEAD
git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>&1
git ls-files | Select-String -Pattern '\.cpcache|\.nrepl-port|target/|node_modules/|\.lsp|\.fasl|\.exe$'
```

PASS: HEAD на ветке этапа, baseline достижим (`$LASTEXITCODE` = 0), артефактов
сборки в индексе нет, перечень изменений объясним объёмом этапа.
BLOCKED: HEAD на `main` или detached HEAD.

### G2. Полнота переноса статики

Проверяй двумя независимыми способами, оба обязательны.

**Способ 1 — счётчики и распределение:**

```powershell
$src = Get-ChildItem '<SRC_STATIC>' -Recurse -File
$dst = Get-ChildItem '<DST_STATIC>' -Recurse -File
"ИСТОЧНИК: {0} файлов, {1:N1} МБ" -f $src.Count, (($src | Measure-Object Length -Sum).Sum/1MB)
"ПРИЁМНИК: {0} файлов, {1:N1} МБ" -f $dst.Count, (($dst | Measure-Object Length -Sum).Sum/1MB)
$src | Group-Object Extension | Sort-Object Count -Descending | Format-Table Name, Count
$dst | Group-Object Extension | Sort-Object Count -Descending | Format-Table Name, Count
```

**Способ 2 — множества путей и хеши:**

```powershell
$srcBase = (Resolve-Path '<SRC_STATIC>').Path
$dstBase = (Resolve-Path '<DST_STATIC>').Path
$s = @{}
Get-ChildItem $srcBase -Recurse -File | ForEach-Object {
  $rel = $_.FullName.Substring($srcBase.Length).TrimStart('\')
  $s[$rel] = (Get-FileHash $_.FullName -Algorithm SHA256).Hash }
$d = @{}
Get-ChildItem $dstBase -Recurse -File | ForEach-Object {
  $rel = $_.FullName.Substring($dstBase.Length).TrimStart('\')
  $d[$rel] = (Get-FileHash $_.FullName -Algorithm SHA256).Hash }
"Только в источнике: {0}" -f (($s.Keys | Where-Object { -not $d.ContainsKey($_) }).Count)
($s.Keys | Where-Object { -not $d.ContainsKey($_) }) | Select-Object -First 50
"Только в приёмнике: {0}" -f (($d.Keys | Where-Object { -not $s.ContainsKey($_) }).Count)
($d.Keys | Where-Object { -not $s.ContainsKey($_) }) | Select-Object -First 50
"Хеш расходится: {0}" -f (($s.Keys | Where-Object { $d.ContainsKey($_) -and $d[$_] -ne $s[$_] }).Count)
```

**Способ 3 — отсутствие подмен:**

```powershell
Get-ChildItem '<DST_STATIC>' -Recurse -File -Include *.html,*.css,*.js |
  Select-String -Pattern 'https?://' | Select-Object Path, LineNumber, Line
Get-ChildItem '<DST_STATIC>' -Recurse -File -Include *.html,*.css,*.js |
  Select-String -Pattern 'placeholder|lorem ipsum|placehold\.co|dummyimage|via\.placeholder|unsplash|picsum|ui-avatars' |
  Select-Object Path, LineNumber, Line
Get-ChildItem '<DST_STATIC>' -Recurse -File | Where-Object { $_.Length -eq 0 } | Select-Object FullName
```

Каждое вхождение внешнего URL классифицируй: «в whitelist» / «нарушение».
Список плейсхолдеров обязан быть пустым. Пустые файлы — FAIL.

PASS: число файлов совпадает, множества путей совпадают, хеши совпадают (или
расхождение разрешено контрактом), подмен и пустых файлов нет.

### G3. Паритет путей и имён

```powershell
Get-ChildItem '<DST_STATIC>' -Recurse -File -Include *.html,*.css |
  Select-String -Pattern '(src|href)="([^"]+\.(css|js|png|jpg|jpeg|svg|ico|woff2?|webp))"' -AllMatches |
  ForEach-Object {
    foreach ($m in $_.Matches) {
      $rel = $m.Groups[2].Value
      if ($rel -match '^https?://') { continue }
      $clean = $rel.TrimStart('/').Split('?')[0]
      "{0} -> {1}" -f $rel, (Test-Path (Join-Path '<DST_STATIC>' $clean))
    }
  }
Get-ChildItem '<DST_STATIC>' -Recurse -File |
  Where-Object { $_.Name -match '\s' -or $_.Name -match '[^\x00-\x7F]' } | Select-Object FullName
```

PASS: все ссылки на ресурсы разрешаются в существующие файлы, структура
каталогов повторяет оригинальную, переименований нет.

### G4. Запуск и остановка

```powershell
Test-Path 'scripts/run-monolith.ps1'
Test-Path 'scripts/import-static.ps1'
Test-Path '.vscode/tasks.json'
(Get-Content '.vscode/tasks.json' -Raw | ConvertFrom-Json).tasks | Select-Object label, isBackground, problemMatcher
```

Затем запуск и проверка готовности:

```powershell
$sw = [Diagnostics.Stopwatch]::StartNew()
$p = Start-Process -FilePath 'powershell' -ArgumentList '-ExecutionPolicy','Bypass','-File','scripts/run-monolith.ps1' -PassThru -WindowStyle Hidden
$ready = $false
for ($i=0; $i -lt 60; $i++) {
  Start-Sleep -Milliseconds 500
  try { $null = Invoke-WebRequest "http://<ADDR>:<ПОРТ>/" -UseBasicParsing -TimeoutSec 2; $ready=$true; break } catch {} }
$sw.Stop()
"Готовность: {0} (за {1:N1} с)" -f $ready, $sw.Elapsed.TotalSeconds
```

Остановка и освобождение порта:

```powershell
Stop-Process -Id $p.Id -Force
Start-Sleep -Seconds 2
(Get-NetTCPConnection -LocalPort <ПОРТ> -State Listen -ErrorAction SilentlyContinue) -ne $null
```

PASS: сервер стартует одной командой, сообщает адрес, готов за 30 секунд,
останавливается, порт освобождён, `tasks.json` валиден и содержит задачи
запуска и остановки.

### G5. Маршруты и отдача статики

Для каждого маршрута контракта — запрос и сверка с ожиданием:

```powershell
$routes = @(
  @{ path='/';        code=200; contains='' }
  @{ path='/healthz'; code=200; contains='' }
)
foreach ($r in $routes) {
  try {
    $resp = Invoke-WebRequest ("http://<ADDR>:<ПОРТ>" + $r.path) -UseBasicParsing -TimeoutSec 10
    $okCode = ($resp.StatusCode -eq $r.code)
    $okBody = ([string]::IsNullOrEmpty($r.contains)) -or ($resp.Content -like ("*" + $r.contains + "*"))
    "{0}: код={1} (ожид {2}) тело_ok={3} -> {4}" -f $r.path, $resp.StatusCode, $r.code, $okBody, ($(if($okCode -and $okBody){'PASS'}else{'FAIL'}))
  } catch { "{0}: ОШИБКА {1}" -f $r.path, $_.Exception.Message }
}
```

По одному файлу каждого расширения — проверка отдачи и типа:

```powershell
$samples = Get-ChildItem '<DST_STATIC>' -Recurse -File | Group-Object Extension | ForEach-Object { $_.Group | Select-Object -First 1 }
foreach ($f in $samples) {
  $rel = $f.FullName.Substring((Resolve-Path 'native').Path.Length).TrimStart('\') -replace '\\','/'
  $url = "http://<ADDR>:<ПОРТ>/" + $rel
  try { $resp = Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 10
        "{0} -> {1} {2}" -f $url, $resp.StatusCode, $resp.Headers['Content-Type'] }
  catch { "{0} -> ОШИБКА {1}" -f $url, $_.Exception.Message }
}
```

PASS: все маршруты отвечают ожидаемым кодом и содержимым, каждый проверенный
ресурс отдаётся с кодом 200. 404 на существующий файл — FAIL (маршрут статики
не покрывает вложенность).

### G6. Каркас и шлюзы

```powershell
Get-ChildItem 'native' -Recurse -File -Include *.asd,*.lisp | Select-Object FullName
clj -M:test; "clj exit: $LASTEXITCODE"
sbcl --noinform --load native/tests/run.lisp; "sbcl exit: $LASTEXITCODE"
Test-Path 'scripts/smoke-monolith.ps1'
powershell -ExecutionPolicy Bypass -File 'scripts/smoke-monolith.ps1'; "smoke exit: $LASTEXITCODE"
Get-Process sbcl -ErrorAction SilentlyContinue | Select-Object Id, StartTime
git status --porcelain
```

Для каждого маршрута контракта найди место в коде (файл:строка) и заполни
таблицу «маршрут → реализация есть / заглушка / отсутствует».

PASS: каркас на месте, каждый маршрут реализован не заглушкой,
`clj -M:test` зелёный, CL-прогон зелёный, репозиторий после аудита чист.

## Ограничения

- Не править файлы. Найденный дефект — строка отчёта с адресатом.
- Не исправлять окружение: установка пакетов, правка `deps.edn`,
  `deps.versions.edn`, `.roomodes`, `.roo/**` запрещены.
- Не выполнять `git push`, merge, rebase, теги — только чтение.
- Не удалять и не перемещать файлы.
- Не оценивать визуальный дизайн: критерий выносится человеку.
- Файл есть ≠ маршрут отвечает. PASS требует ответа сервера или зелёного прогона.
- Не выполненная проверка — NOT_VERIFIED, а не PASS.
- Вердикт только PASS / FAIL / BLOCKED / NOT_VERIFIED. Формулировки «в целом
  работает» запрещены.

## Формат ответа

### 1. Вердикт

`ЭТАП ПРИНЯТ` / `ЭТАП НЕ ПРИНЯТ` / `АУДИТ ЗАБЛОКИРОВАН` + `(PASS n/7, FAIL: ...)`.

### 2. Матрица гейтов

| Гейт | Проверка | Статус | Доказательство |
|---|---|---|---|
| G0 | Окружение и контракт | | |
| G1 | Ветка и история | | |
| G2 | Полнота переноса | | |
| G3 | Паритет путей | | |
| G4 | Запуск и остановка | | |
| G5 | Маршруты и статика | | |
| G6 | Каркас и шлюзы | | |

### 3. Детали по гейтам

Для каждого: что проверено, что получено (числа и фрагменты вывода), вывод.

Обязательно две таблицы:

**Перенос статики** — показатель / источник / приёмник / расхождение
(файлы, объём, расширения, совпадение хешей).

**Маршруты** — метод / путь / ожидание / факт / статус.

### 4. Блокеры (при FAIL)

Для каждого: что (путь, строка) / почему блокер / адресат исправления
(`deploy`, `coder`, `spec`, `git`, человек) / как проверить после исправления.

### 5. Риски и допущения

Что проверено косвенно, какие параметры взяты по умолчанию, что может
сломаться на другой машине.

### 6. Точки подтверждения человека

1. **Визуальная идентичность** — открыть Python-версию и Lisp-версию рядом,
   сравнить главную и две внутренние страницы: компоновка, шрифты, цвета,
   изображения, перечислить конкретные расхождения.
2. **Отсутствие внешних запросов** — DevTools → Network, обновить страницу,
   убедиться, что все запросы идут на `127.0.0.1`.
3. **Крупные файлы** (>5 МБ) — оставлять в git или выносить.
4. **Имя ветки**, если отличается от конвенции — подтвердить отклонение.

### 7. Сводка для чата

Пять строк: вердикт; файлы статики источник/приёмник; маршруты PASS из общего;
шлюзы; следующий шаг.

### 8. Следующий шаг

- `ПРИНЯТ` → этап 06 (🏷️ Git).
- FAIL G2/G3 → 🚀 Деплой, повторный импорт.
- FAIL G5/G6 → 💻 Кодер, правка по блокерам.
- FAIL G1 → 🏷️ Git, приведение ветки в порядок.
- BLOCKED → человек, устранить причину.
