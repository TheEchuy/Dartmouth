#Requires -Version 5.1
<#
.SYNOPSIS
    Проверяет окружение Common Lisp и подсказывает следующий шаг.

.DESCRIPTION
    Ничего не устанавливает. Только диагностирует: SBCL, ASDF, Quicklisp,
    hunchentoot, наличие templates/static в Python-версии, состояние ветки.

    Запускать перед снятием blocked с E3 и перед E4.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\check-env.ps1
#>
param([string]$Root = (Get-Location).Path)

$ErrorActionPreference = 'Continue'

function Line { param([string]$Text, [string]$Color = 'Gray')
    Write-Host $Text -ForegroundColor $Color }

Write-Host ""
Write-Host "== Проверка окружения: порт Native Events на Lisp ==" -ForegroundColor White
Write-Host ("Корень: {0}" -f $Root)
Write-Host ""

# --- 1. Инструменты ---
Write-Host "[1] Инструменты" -ForegroundColor White
$need = @{
    'git'     = 'git --version'
    'sbcl'    = 'sbcl --version'
    'java'    = 'java -version'
    'clj'     = 'clj -version'
    'node'    = 'node --version'
    'npx'     = 'npx --version'
}
foreach ($k in @('git','sbcl','java','clj','node','npx')) {
    $cmd = Get-Command $k -ErrorAction SilentlyContinue
    if ($cmd) {
        $v = (& $k --version 2>&1 | Select-Object -First 1)
        Line ("  {0,-6} OK    {1}" -f $k, $v) 'Green'
    } else {
        Line ("  {0,-6} НЕТ   отсутствует в PATH" -f $k) 'Red'
    }
}
Write-Host ""

# --- 2. Quicklisp и hunchentoot ---
Write-Host "[2] Quicklisp и hunchentoot" -ForegroundColor White
$sbclrc  = Join-Path $env:USERPROFILE '.sbclrc'
$qlDir   = Join-Path $env:USERPROFILE 'quicklisp'
Line ("  quicklisp каталог: {0} -> {1}" -f $qlDir, (Test-Path $qlDir)) $(if (Test-Path $qlDir) {'Green'} else {'Yellow'})
Line ("  .sbclrc:           {0} -> {1}" -f $sbclrc, (Test-Path $sbclrc)) $(if (Test-Path $sbclrc) {'Green'} else {'Yellow'})

if ((Get-Command sbcl -ErrorAction SilentlyContinue) -and (Test-Path $sbclrc)) {
    Write-Host "  проверка загрузки hunchentoot (может занять до минуты)..." -ForegroundColor DarkGray
    $out = & sbcl --noinform --non-interactive `
        --eval '(ql:quickload :hunchentoot :silent t)' `
        --eval '(format t "~%HUNCHENTOOT-~a~%" (if (find-package :hunchentoot) "OK" "MISSING"))' 2>&1
    $hit = $out | Select-String -Pattern 'HUNCHENTOOT-(OK|MISSING)'
    if ($hit) { Line ("  {0}" -f $hit.Matches[0].Value) $(if ($hit -match 'OK') {'Green'} else {'Red'}) }
    else { Line "  не удалось проверить (смотри вывод вручную)" 'Yellow' }
} else {
    Line "  пропущено: нет sbcl или .sbclrc" 'Yellow'
}
Write-Host ""

# --- 3. Исходники Python-версии ---
Write-Host "[3] Исходники Python-версии" -ForegroundColor White
$legacy = Join-Path $Root 'legacy\python-site'
Line ("  каталог: {0} -> {1}" -f $legacy, (Test-Path $legacy)) $(if (Test-Path $legacy) {'Green'} else {'Red'})
if (Test-Path $legacy) {
    foreach ($d in @('templates','static','pages')) {
        $p = Join-Path $legacy $d
        $exists = Test-Path $p
        $count = if ($exists) { (Get-ChildItem $p -Recurse -File).Count } else { 0 }
        $color = if ($exists -and $count -gt 0) {'Green'} elseif ($exists) {'Yellow'} else {'Red'}
        Line ("    {0,-10} -> {1} (файлов: {2})" -f $d, $exists, $count) $color
    }

    # чем рендерит Flask: шаблоны из файлов или строки в коде?
    $app = Join-Path $legacy 'app.py'
    if (Test-Path $app) {
        $src = Get-Content $app -Raw
        $renderFile   = ($src | Select-String -Pattern 'render_template\(' -AllMatches).Matches.Count
        $renderString = ($src | Select-String -Pattern 'render_template_string\(' -AllMatches).Matches.Count
        Line ("    app.py: render_template={0}, render_template_string={1}" -f $renderFile, $renderString) 'Gray'
        if ($renderFile -gt 0 -and $renderString -eq 0) {
            Line "    ВЫВОД: Flask ищет файлы в templates/ — каталог обязателен для E4" 'Yellow'
        } elseif ($renderString -gt 0) {
            Line "    ВЫВОД: разметка внутри app.py (render_template_string) — отдельный templates/ не нужен" 'Green'
        }
    }
}
Write-Host ""

# --- 4. Git ---
Write-Host "[4] Git" -ForegroundColor White
Line ("  ветка:     {0}" -f (& git rev-parse --abbrev-ref HEAD 2>$null)) 'Gray'
$upstream = & git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>&1
if ($LASTEXITCODE -eq 0) { Line ("  upstream:  {0}" -f $upstream) 'Green' }
else { Line "  upstream:  не настроен (ветка не опубликована)" 'Yellow' }
$dirty = & git status --porcelain
if ([string]::IsNullOrWhiteSpace($dirty)) { Line "  дерево:    чистое" 'Green' }
else { Line ("  дерево:    изменено файлов: {0}" -f ($dirty -split "`n").Count) 'Yellow' }
Write-Host ""

# --- 5. Мусор и права ---
Write-Host "[5] Гигиена" -ForegroundColor White
$junk = @('native-events-mvp','ne-lisp-port')
foreach ($j in $junk) {
    if (Test-Path (Join-Path $Root $j)) { Line ("  остаток: {0} (можно удалить)" -f $j) 'Yellow' }
}
$roomodes = Join-Path $Root '.roomodes'
if (Test-Path $roomodes) {
    $t = Get-Content $roomodes -Raw
    $hasStatic = $t.Contains('native/static')
    Line ("  .roomodes: coder native/static -> {0}" -f $hasStatic) $(if ($hasStatic) {'Green'} else {'Yellow'})
}
Write-Host ""
Write-Host "Готово." -ForegroundColor White
