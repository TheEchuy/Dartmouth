# BOOTSTRAP-DARTMOUTH — ключ зажигания

Ты исполняешь этот файл в базовом режиме Roo Code. Кастомных режимов Дартмута
пока нет — они появятся после установки слоя `.roo/` из папки
`bootstrap-layer/`.

Работай по шагам сверху вниз. Где написано **ОСТАНОВИСЬ** — остановись,
выведи отчёт, жди ответа человека.

**Цель:** из состояния «папка с бустрапом и слоем» получить рабочий репозиторий
Дартмута с активными режимами-оркестраторами и либо проверенным окружением
Lisp (если в репозитории есть каркас), либо готовностью к анкете 🚀 Деплой.

- Источник эталона: `https://github.com/TheEchuy/Dartmouth.git`
- Платформа: Windows, PowerShell. `curl` — алиас `Invoke-WebRequest`, для
  настоящего curl используй `curl.exe`. Перенос строки — обратный апостроф.
  `head`, `grep`, `export` недоступны: используй `Select-Object -First`,
  `Select-String`, `$env:VAR`.

---

## ШАГ 0. Префлайт (только чтение)

1. Каталог и содержимое:

   ```powershell
   Get-Location
   Get-ChildItem -Force | Select-Object Mode, Length, Name
   ```

2. Слой на месте:

   ```powershell
   Test-Path .\bootstrap-layer
   Get-ChildItem .\bootstrap-layer -File | Select-Object -ExpandProperty Name
   ```

   Ожидается 14 файлов. Нет папки или файлов меньше — **ОСТАНОВИСЬ**:
   без слоя режимы не установить.

3. Инструменты (ничего не устанавливай):

   ```powershell
   foreach ($t in 'git','java','clj','sbcl','node','npx') {
     $c = Get-Command $t -ErrorAction SilentlyContinue
     if ($c) { "{0}: {1}" -f $t, (& $t --version 2>&1 | Select-Object -First 1) }
     else    { "{0}: ОТСУТСТВУЕТ" -f $t }
   }
   ```

4. Состояние источника (информационно, не блокирует):

   ```powershell
   git ls-remote --heads https://github.com/TheEchuy/Dartmouth.git
   ```

   Три исхода:
   - есть строки `refs/heads/...` → режим «эталон есть», зафиксируй имя ветки;
   - пустой вывод → режим «эталон пуст», слой будет единственным источником
     конфигурации;
   - ошибка/403/таймаут → сеть. Сообщи и предложи повторить или использовать
     только слой.

**ОСТАНОВИСЬ.** Покажи: состояние каталога, число файлов слоя, версии
инструментов и отсутствующие, исход проверки источника. Запроси подтверждение.

---

## ШАГ 1. Репозиторий

### 1.1. Эталон есть (ветка `<ВЕТКА>` из шага 0)

Каталог непустой (в нём бустрап и слой), поэтому `clone .` не подходит:

```powershell
git init
git remote add origin https://github.com/TheEchuy/Dartmouth.git
git fetch --depth=1 origin <ВЕТКА>
git checkout -f -b <ВЕТКА> origin/<ВЕТКА>
```

`checkout -f` перезапишет отслеживаемые файлы. Если в репозитории есть свои
`.roomodes` и `.roo/` — они станут источником правды, и на шаге 2 слой
копироваться не будет (правило «не перезаписывать существующее»).

### 1.2. Эталон пуст

```powershell
git init
git remote add origin https://github.com/TheEchuy/Dartmouth.git
git branch -M main
```

Каркас проекта (`src/`, `native/`, `deps.edn`) на этом шаге **не создаётся**:
его создаст 🚀 Деплой по анкете.

### 1.3. Проверка

```powershell
git remote -v
git status
git log --oneline -5
```

Если `origin` уже существовал с другим URL — **ОСТАНОВИСЬ** и сообщи.

---

## ШАГ 2. Установка слоя `.roo/`.roomodes`

Карта копирования (файл слоя → целевой путь):

| Файл слоя | Целевой путь |
|---|---|
| `01-roomodes.yaml` | `.roomodes` |
| `02-rules-00-core.md` | `.roo/rules/00-core.md` |
| `03-rules-deploy.md` | `.roo/rules-deploy/00-deploy.md` |
| `04-rules-upgrade-research.md` | `.roo/rules-upgrade-research/00-research.md` |
| `05-rules-upgrade-exec.md` | `.roo/rules-upgrade-exec/00-upgrade.md` |
| `06-rules-spec.md` | `.roo/rules-spec/00-spec.md` |
| `07-rules-coder.md` | `.roo/rules-coder/00-coder.md` |
| `08-rules-tester.md` | `.roo/rules-tester/00-tester.md` |
| `09-rules-reviewer.md` | `.roo/rules-reviewer/00-reviewer.md` |
| `10-rules-refactor.md` | `.roo/rules-refactor/00-refactor.md` |
| `11-rules-binary-build.md` | `.roo/rules-binary-build/00-binary-build.md` |
| `12-rules-git.md` | `.roo/rules-git/00-git.md` |
| `13-mcp.json` | `.roo/mcp.json` |
| `14-rooignore` | `.rooignore` |

Правила копирования:
- целевого файла нет → скопировать;
- целевой файл есть → **не перезаписывать**, вывести «оставлен существующий»;
- родительский каталог создать при необходимости.

```powershell
$map = @{
  '01-roomodes.yaml'            = '.roomodes'
  '02-rules-00-core.md'         = '.roo/rules/00-core.md'
  '03-rules-deploy.md'          = '.roo/rules-deploy/00-deploy.md'
  '04-rules-upgrade-research.md'= '.roo/rules-upgrade-research/00-research.md'
  '05-rules-upgrade-exec.md'    = '.roo/rules-upgrade-exec/00-upgrade.md'
  '06-rules-spec.md'            = '.roo/rules-spec/00-spec.md'
  '07-rules-coder.md'           = '.roo/rules-coder/00-coder.md'
  '08-rules-tester.md'          = '.roo/rules-tester/00-tester.md'
  '09-rules-reviewer.md'        = '.roo/rules-reviewer/00-reviewer.md'
  '10-rules-refactor.md'        = '.roo/rules-refactor/00-refactor.md'
  '11-rules-binary-build.md'    = '.roo/rules-binary-build/00-binary-build.md'
  '12-rules-git.md'             = '.roo/rules-git/00-git.md'
  '13-mcp.json'                 = '.roo/mcp.json'
  '14-rooignore'                = '.rooignore'
}
foreach ($k in $map.Keys) {
  $src = Join-Path 'bootstrap-layer' $k
  $dst = $map[$k]
  if (Test-Path $dst) {
    Write-Host "оставлен существующий: $dst"
  } else {
    $dir = Split-Path $dst -Parent
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    Copy-Item $src $dst
    Write-Host "скопирован: $src -> $dst"
  }
}
```

Проверка результата:

```powershell
'.roomodes','.roo/rules/00-core.md','.roo/mcp.json','.rooignore' |
  ForEach-Object { "{0}: {1}" -f $_, (Test-Path $_) }
```

---

## ШАГ 3. Проверка конфигурации агентов

1. Выведи слаги режимов:

   ```powershell
   Select-String -Path .roomodes -Pattern '^\s*-\s*slug:\s*(\S+)' |
     ForEach-Object { $_.Matches[0].Groups[1].Value }
   ```

2. Сверь с эталонным набором из десяти:
   `deploy`, `upgrade-research`, `upgrade-exec`, `spec`, `coder`, `tester`,
   `reviewer`, `refactor`, `binary-build`, `git`.
   Дополнительные слаги допустимы — отметь их в отчёте.

3. Проверь, что у каждого режима задан `groups`, а у режимов с правкой —
   `fileRegex`. Режимы без ограничения записи — дефект, зафиксируй в отчёте,
   но **не правь** `.roomodes` сам.

4. JSON-файлы парсятся:

   ```powershell
   foreach ($f in '.roo/mcp.json','.vscode/tasks.json','pwa/manifest.json') {
     if (Test-Path $f) {
       try { Get-Content $f -Raw | ConvertFrom-Json | Out-Null; "$f : OK" }
       catch { "$f : НЕВАЛИДНЫЙ JSON" }
     }
   }
   ```

**ОСТАНОВИСЬ.** Выведи список слагов и таблицу «слаг — есть fileRegex».
Попроси человека перезагрузить окно: `Ctrl+Shift+P` → `Developer: Reload Window`.

Продолжай **только после подтверждения**, что селектор режимов показывает
кастомные режимы. Если не показывает:
- `.roomodes` должен лежать в корне открытого workspace, не в подпапке;
- проверь YAML: частые причины — табы вместо пробелов, несогласованные
  отступы в `roleDefinition`, незакавыченный `fileRegex` с двоеточием;
- выведи первые 30 строк `.roomodes` для разбора.

---

## ШАГ 4. Верификация Lisp

Выполняется **только если** в репозитории есть каркас: `deps.edn`, `src/`,
`test/`. Если каркаса нет (пустой репозиторий, шаг 1.2) — пропусти шаг 4
и перейди к шагу 5 с пометкой «каркас отсутствует».

```powershell
Test-Path deps.edn; Test-Path src; Test-Path test; Test-Path native
```

Если каркас есть:

1. `clj -M:test` — ожидается зелёный прогон. Красный → **ОСТАНОВИСЬ**,
   приложи вывод, deps-файлы не правь.
2. `sbcl --noinform --load native/tests/run.lisp` — ожидается `SMOKE OK`.
   Ошибка про ASDF/Quicklisp → **ОСТАНОВИСЬ**, это окружение, а не код.
3. `docs/context.md` существует и содержит разделы «Распределение диалектов»
   и «Слой бинарей»:

   ```powershell
   Select-String -Path docs/context.md -Pattern '^##\s'
   ```

**Не выполняй** на этом шаге: запуск серверов, сборку бинаря, установку
пакетов, `git push`.

---

## ШАГ 5. Отчёт и эстафета

1. Отчёт: репозиторий, ветка, хеш HEAD; список слагов и подтверждение, что
   режимы видны; какие файлы слоя скопированы и какие оставлены
   существующими; версии инструментов и отсутствующие; результат
   `clj -M:test` и CL-смока либо пометка «каркас отсутствует»; дефекты
   конфигурации; что сознательно не делалось.

2. Дальнейший маршрут:
   - **каркас есть** → переключиться в 📐 Специф и передать промпт на
     генерацию `readme.md` целевого проекта;
   - **каркаса нет** → переключиться в 🚀 Деплой и запустить анкету
     (`/init`), затем `/stack`.

   В обоих случаях это следующий запрос, не часть этого файла.

3. Заверши строкой:

   > Слой `.roo/` установлен, режимы активны. Следующий этап — <маршрут из
   > п.2>. Отдельный запрос.

---

## Запреты для всего файла

- Не редактировать `.roomodes` и `.roo/**` вручную. Единственный источник —
  файлы слоя `bootstrap-layer/`. Найден дефект — отчёт, не правка.
- Не перезаписывать существующие конфигурационные файлы при копировании слоя.
- Не устанавливать инструменты, не менять версии, не править `deps.edn` и
  `deps.versions.edn`.
- Версии не брать из памяти: только проверка в интернете и фиксация в
  `deps.versions.edn`.
- Не выполнять `git push`, не создавать теги, не делать force-push.
- Не запускать фоновые серверы, сборку бинарей, деплой.
- Не создавать отсутствующие артефакты проекта «по памяти». Отсутствие
  каркаса — не ошибка, а состояние, которое закрывает 🚀 Деплой.
- При каждом **ОСТАНОВИСЬ** — ждать ответа человека.
