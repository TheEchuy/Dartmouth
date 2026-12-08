#Requires -Version 5.1
<#
.SYNOPSIS
    Расширяет fileRegex в .roomodes и в источнике слоя: coder += native/static,
    deploy += .roo.

.DESCRIPTION
    Идемпотентно. Правит только строки fileRegex, остальной файл не трогает.
    Пишет UTF-8 без BOM. Делает резервную копию с меткой времени.

    Зачем:
      coder  — без native/static/** кодер не может ни положить статику,
               ни поправить ссылки в HTML (этап E4/E5);
      deploy — без .roo/** деплой не может применять слой .roo/ и .roomodes.

.PARAMETER Root
    Корень репозитория. По умолчанию — текущий каталог.

.PARAMETER DryRun
    Показать изменения, ничего не записывая.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\fix-file-regex.ps1 -DryRun

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\fix-file-regex.ps1
#>
param(
    [string]$Root = (Get-Location).Path,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# coder: было -> стало
$CODER_OLD = '^src/.*\.clj$|^native/.*\.(lisp|asd)$'
$CODER_NEW = '^src/.*\.clj$|^native/.*\.(lisp|asd)$|^native/static/.*\.(html|css|js|png|jpg|jpeg|svg|ico|webp|woff2?)$'

# deploy: вставляем фрагмент перед |scripts/
$DEPLOY_ANCHOR = '|scripts/'
$DEPLOY_INSERT = '|\.roo/.*'

function Read-Utf8 {
    param([string]$Path)
    if (-not (Test-Path $Path)) { return $null }
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

function Write-Utf8 {
    param([string]$Path, [string]$Text)
    $dir = [System.IO.Path]::GetDirectoryName($Path)
    if ($dir -and -not (Test-Path $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Text, $utf8NoBom)
}

function Fix-Roomodes {
    param([string]$Path, [string]$Label)

    $text = Read-Utf8 $Path
    if ($null -eq $text) {
        Write-Host ("  [{0}] файл отсутствует: {1}" -f $Label, $Path) -ForegroundColor DarkGray
        return $false
    }

    $changes = @()

    # --- coder ---
    if ($text.Contains($CODER_NEW)) {
        Write-Host ("  [{0}] coder: native/static/** уже есть" -f $Label) -ForegroundColor DarkGray
    } elseif ($text.Contains($CODER_OLD)) {
        $text = $text.Replace($CODER_OLD, $CODER_NEW)
        $changes += 'coder: добавлен native/static/** в fileRegex'
    } else {
        Write-Host ("  [{0}] coder: строка fileRegex не найдена в ожидаемом виде" -f $Label) -ForegroundColor Yellow
        Write-Host ("         ожидалась подстрока: {0}" -f $CODER_OLD) -ForegroundColor DarkGray
    }

    # --- deploy ---
    # Проверка по 'deps' (а не 'deps.versions.edn'): в YAML точка экранирована
    # как \. и буквальный поиск с точкой строку не найдёт.
    $lines = $text -split "`n"
    $deployIndex = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i]
        if ($l.Contains('fileRegex') -and $l.Contains('deps') -and $l.Contains('scripts/')) {
            $deployIndex = $i
            break
        }
    }

    if ($deployIndex -lt 0) {
        Write-Host ("  [{0}] deploy: строка fileRegex не найдена" -f $Label) -ForegroundColor Yellow
    } elseif ($lines[$deployIndex].Contains('\.roo/')) {
        Write-Host ("  [{0}] deploy: .roo/** уже есть" -f $Label) -ForegroundColor DarkGray
    } elseif ($lines[$deployIndex].Contains($DEPLOY_ANCHOR)) {
        $lines[$deployIndex] = $lines[$deployIndex].Replace($DEPLOY_ANCHOR, $DEPLOY_INSERT + $DEPLOY_ANCHOR)
        $text = $lines -join "`n"
        $changes += 'deploy: добавлен .roo/** в fileRegex'
    } else {
        Write-Host ("  [{0}] deploy: не найдена точка вставки '{1}'" -f $Label, $DEPLOY_ANCHOR) -ForegroundColor Yellow
    }

    if ($changes.Count -eq 0) {
        Write-Host ("  [{0}] изменений нет" -f $Label) -ForegroundColor DarkGray
        return $false
    }

    foreach ($c in $changes) {
        Write-Host ("  [{0}] {1}" -f $Label, $c) -ForegroundColor Yellow
    }

    if ($DryRun) {
        Write-Host ("  [{0}] DRY-RUN: запись пропущена" -f $Label) -ForegroundColor Cyan
        return $true
    }

    $backup = "{0}.bak-{1}" -f $Path, (Get-Date -Format 'yyyyMMdd-HHmmss')
    Copy-Item $Path $backup -Force
    Write-Host ("  [{0}] резервная копия: {1}" -f $Label, (Split-Path $backup -Leaf)) -ForegroundColor DarkGray

    Write-Utf8 $Path $text
    Write-Host ("  [{0}] записан: {1}" -f $Label, $Path) -ForegroundColor Green
    return $true
}

function Show-Regex {
    param([string]$Path, [string]$Label)
    $text = Read-Utf8 $Path
    if ($null -eq $text) { return }

    Write-Host ("  [{0}]" -f $Label) -ForegroundColor White
    $slug = $null
    foreach ($l in ($text -split "`n")) {
        if ($l -match '^[ \t]*-[ \t]*slug:[ \t]*(\S+)') { $slug = $Matches[1] }
        if ($l -match 'fileRegex:') {
            Write-Host ("    {0,-16} {1}" -f $slug, $l.Trim())
        }
    }
}

# ---------------------------------------------------------------------------

Write-Host ""
Write-Host "== Фикс fileRegex: coder += native/static, deploy += .roo ==" -ForegroundColor White
Write-Host ("Корень: {0}" -f $Root)
if ($DryRun) { Write-Host "Режим: DRY-RUN (ничего не записывается)" -ForegroundColor Cyan }
Write-Host ""

$roomodes    = Join-Path $Root '.roomodes'
$roomodesTxt = Join-Path $Root '.roomodes.txt'
$layer       = Join-Path $Root 'docs\bootstrap\layer\01-roomodes.yaml'

Write-Host "[0/3] Проверка файлов"

if (Test-Path $roomodesTxt) {
    Write-Host "  ОШИБКА: найден .roomodes.txt — Windows дописал расширение." -ForegroundColor Red
    Write-Host "  Переименуй в .roomodes (включи показ расширений) и запусти снова." -ForegroundColor Red
    exit 2
}

if (-not (Test-Path $roomodes)) {
    Write-Host "  ОШИБКА: .roomodes не найден в $Root" -ForegroundColor Red
    Write-Host "  Открой в VS Code корень репозитория и запусти скрипт оттуда." -ForegroundColor Red
    exit 2
}

Write-Host "  .roomodes найден" -ForegroundColor Green
if (Test-Path $layer) {
    Write-Host "  источник слоя найден: docs/bootstrap/layer/01-roomodes.yaml" -ForegroundColor Green
} else {
    Write-Host "  источник слоя отсутствует — правится только .roomodes" -ForegroundColor DarkGray
}
Write-Host ""

Write-Host "[1/3] .roomodes"
Fix-Roomodes -Path $roomodes -Label 'root' | Out-Null
Write-Host ""

Write-Host "[2/3] docs/bootstrap/layer/01-roomodes.yaml"
if (Test-Path $layer) {
    Fix-Roomodes -Path $layer -Label 'layer' | Out-Null
} else {
    Write-Host "  пропущено" -ForegroundColor DarkGray
}
Write-Host ""

Write-Host "[3/3] Итоговые fileRegex"
Show-Regex -Path $roomodes -Label 'root'
Write-Host ""

$final = Read-Utf8 $roomodes
$coderOk  = $final.Contains('^native/static/.*\.(html|css|js|png|jpg|jpeg|svg|ico|webp|woff2?)$')
$deployOk = ($final -split "`n" | Where-Object {
    $_ -like '*fileRegex*' -and $_ -like '*deps*' -and $_ -like '*\.roo/*'
}).Count -gt 0

Write-Host "Проверка:"
Write-Host ("  coder: native/static/** -> {0}" -f $(if ($coderOk) { 'OK' } else { 'НЕТ' })) -ForegroundColor $(if ($coderOk) { 'Green' } else { 'Red' })
Write-Host ("  deploy: .roo/**        -> {0}" -f $(if ($deployOk) { 'OK' } else { 'НЕТ' })) -ForegroundColor $(if ($deployOk) { 'Green' } else { 'Red' })
Write-Host ""

if ($DryRun) {
    Write-Host "DRY-RUN: изменения не записаны. Запусти без -DryRun, чтобы применить." -ForegroundColor Cyan
    Write-Host ""
    exit 0
}

if ($coderOk -and $deployOk) {
    Write-Host "РЕЗУЛЬТАТ: OK — права расширены" -ForegroundColor Green
    Write-Host ""
    Write-Host "Дальше: Ctrl+Shift+P -> Developer: Reload Window" -ForegroundColor White
    Write-Host ""
    exit 0
}

Write-Host "РЕЗУЛЬТАТ: ПРОВЕРЬ ВРУЧНУЮ — одна из правок не применилась" -ForegroundColor Yellow
Write-Host "  Смотри секцию 'Итоговые fileRegex' выше и поправь строку руками." -ForegroundColor Yellow
Write-Host ""
exit 1
