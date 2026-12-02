# Этап 01 — адресат: `git`, контур B, ветка `task/native-events-mvp`

## Задача

Создать рабочую ветку этапа Native Events MVP от зафиксированного baseline
`main` (тег `v0.0.0`) и опубликовать её.

## Контекст

Baseline 0.0.0 живёт в `main` с аннотированным тегом. Ветки версий не
создаются: версия фиксируется тегом на `main`, а работы ведутся в ветках
`task/<slug>`, `refactor/<slug>`, `upgrade/<версия>`, `build/<имя>`.

## Пошаговые требования

### ШАГ 0. Префлайт (только чтение)

```powershell
git status --porcelain
git rev-parse --abbrev-ref HEAD
git log --oneline -3
git tag -n1
git remote -v
```

Требования:
- рабочее дерево чистое (`git status --porcelain` пуст);
- текущая ветка `main`;
- тег `v0.0.0` присутствует;
- `origin` указывает на целевой репозиторий.

Любое требование не выполнено — **ОСТАНОВИСЬ** и покажи расхождение.
Рабочее дерево грязное — перечисли незакоммиченные файлы, не коммить их.

### ШАГ 1. Создание ветки

```powershell
git checkout -b task/native-events-mvp main
git branch --show-current
```

Если человек указал иное имя — используй его и отметь отклонение от конвенции
в отчёте.

### ШАГ 2. Сводка и подтверждение

**ОСТАНОВИСЬ.** Покажи:
- имя ветки и базовый коммит (`git rev-parse --short HEAD`);
- число отслеживаемых файлов (`git ls-files | Measure-Object -Line`);
- подтверждение наличия `.roomodes`, `.roo/mcp.json`, `docs/bootstrap/`;
- целевой remote URL.

Запроси подтверждение на публикацию.

### ШАГ 3. Публикация

```powershell
git push -u origin task/native-events-mvp
git ls-remote --heads origin
```

## Критерии готовности

- HEAD на ветке `task/native-events-mvp`;
- ветка создана от `main`, baseline достижим:
  `git merge-base --is-ancestor v0.0.0 HEAD; $LASTEXITCODE` → `0`;
- файлы снапшота без изменений (`git diff --stat main...HEAD` пуст);
- ветка отслеживает `origin/task/native-events-mvp`;
- в отчёте: имя ветки, базовый и текущий хеши, число файлов.

## Запреты

- Не редактировать файлы проекта — этот режим не имеет права правки.
- Не переносить и не удалять артефакты `docs/bootstrap/`.
- Никаких `--force`, `--force-with-lease`, `rebase`, переписывания истории.
- Не вливать ветку в `main` на этом этапе.
- Не создавать тег — тег этапа ставится после аудита (этап 06).
