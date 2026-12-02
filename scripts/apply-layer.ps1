<#
.SYNOPSIS
    Идемпотентное применение слоя конфигурации Roo Code из docs/bootstrap/layer.

.DESCRIPTION
    Владелец: режим «🚀 Деплой». Запуск — только человеком из терминала.
    Скрипт создаёт отсутствующие целевые файлы и НЕ перезаписывает существующие
    (политика [KEEP]). Контракт: docs/tasks/mvp-cycle.md, раздел 7.

.PARAMETER LayerRoot
    Корень слоя. По умолчанию <repo>/docs/bootstrap/layer.

.PARAMETER RepoRoot
    Корень репозитория, куда применяется слой. По умолчанию — корень репозитория.

.PARAMETER CommandsOnly
    Применять только карту commands/*.

.PARAMETER WhatIf
    Ничего не писать, только показать план ([WHATIF COPY] / [WHATIF KEEP]).

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts/apply-layer.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts/apply-layer.ps1 -CommandsOnly -WhatIf
#>
[CmdletBinding()]
param(
    [string]$LayerRoot,
    [string]$RepoRoot,
    [switch]$CommandsOnly,
    [switch]$WhatIf
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

# --- Карта «файл слоя -> целевой путь» (порядок важен) -----------------------
# Новые файлы слоя добавляются только правкой этой карты и документации.
$map = [ordered]@{
    '01-roomodes.yaml'             = '.roomodes'
    '02-rules-00-core.md'          = '.roo/rules/00-core.md'
    '02b-rules-bureaucrat.md'      = '.roo/rules-bureaucrat/00-bureaucrat.md'
    '03-rules-deploy.md'           = '.roo/rules-deploy/00-deploy.md'
    '04-rules-upgrade-research.md' = '.roo/rules-upgrade-research/00-research.md'
    '05-rules-upgrade-exec.md'     = '.roo/rules-upgrade-exec/00-upgrade.md'
    '06-rules-spec.md'             = '.roo/rules-spec/00-spec.md'
    '07-rules-coder.md'            = '.roo/rules-coder/00-coder.md'
    '08-rules-tester.md'           = '.roo/rules-tester/00-tester.md'
    '09-rules-reviewer.md'         = '.roo/rules-reviewer/00-reviewer.md'
    '10-rules-refactor.md'         = '.roo/rules-refactor/00-refactor.md'
    '11-rules-binary-build.md'     = '.roo/rules-binary-build/00-binary-build.md'
    '12-rules-git.md'              = '.roo/rules-git/00-git.md'
    '13-mcp.json'                  = '.roo/mcp.json'
    '14-rooignore'                 = '.rooignore'
    'commands/init.md'             = '.roo/commands/init.md'
    'commands/stack.md'            = '.roo/commands/stack.md'
    'commands/mvp.md'              = '.roo/commands/mvp.md'
    'commands/integrity.md'        = '.roo/commands/integrity.md'
}

# --- Разрешение путей ---------------------------------------------------------
if ($PSScriptRoot) {
    $scriptDir = $PSScriptRoot
} elseif ($PSCommandPath) {
    $scriptDir = Split-Path -Parent $PSCommandPath
} else {
    $scriptDir = Join-Path (Get-Location).Path 'scripts'
}

if (-not (Test-Path -LiteralPath $scriptDir -PathType Container)) {
    Write-Output "[ERROR] не удалось определить каталог скрипта: $scriptDir"
    exit 1
}

$repoCandidate = Split-Path $scriptDir -Parent
if ($PSBoundParameters.ContainsKey('RepoRoot')) {
    if (-not (Test-Path -LiteralPath $RepoRoot -PathType Container)) {
        Write-Output "[ERROR] -RepoRoot не существует: $RepoRoot"
        exit 2
    }
    $repo = (Resolve-Path -LiteralPath $RepoRoot).Path
} else {
    $repo = (Resolve-Path -LiteralPath $repoCandidate).Path
}

if ($PSBoundParameters.ContainsKey('LayerRoot')) {
    $layer = $LayerRoot
} else {
    $layer = Join-Path $repo 'docs/bootstrap/layer'
}

if (-not (Test-Path -LiteralPath $layer -PathType Container)) {
    Write-Output "[ERROR] каталог слоя не найден: $layer"
    exit 1
}
$layer = (Resolve-Path -LiteralPath $layer).Path

# --- Отбор строк карты --------------------------------------------------------
$keys = @($map.Keys)
if ($CommandsOnly) {
    $keys = @($keys | Where-Object { $_ -like 'commands/*' })
    if ($keys.Count -eq 0) {
        Write-Output "[ERROR] в карте нет строк commands/*"
        exit 2
    }
}

# --- Предварительная проверка источников (всё или ничего) ---------------------
$sourcesOk = $true
foreach ($key in $keys) {
    $src = Join-Path $layer $key
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) {
        Write-Output "[ERROR] нет исходного файла слоя: $src"
        $sourcesOk = $false
    }
}
if (-not $sourcesOk) {
    Write-Output "SUMMARY copied=0 kept=0 errors=$($keys.Count) whatif=$($WhatIf.ToString().ToLower()) exit=1"
    exit 1
}

# --- Применение ---------------------------------------------------------------
$copied = 0
$kept = 0
$errors = 0

foreach ($key in $keys) {
    $src = Join-Path $layer $key
    $relative = $map[$key]
    $dst = Join-Path $repo $relative
    $dstDisplay = $relative -replace '\\', '/'
    $srcDisplay = "docs/bootstrap/layer/$($key -replace '\\', '/')"

    try {
        if (Test-Path -LiteralPath $dst) {
            $kept++
            if ($WhatIf) { Write-Output "[WHATIF KEEP] $dstDisplay" }
            else { Write-Output "[KEEP] $dstDisplay" }
        } else {
            if ($WhatIf) {
                $copied++
                Write-Output "[WHATIF COPY] $srcDisplay -> $dstDisplay"
            } else {
                $parent = Split-Path -Parent $dst
                if ($parent -and -not (Test-Path -LiteralPath $parent)) {
                    New-Item -ItemType Directory -Force -Path $parent | Out-Null
                }
                Copy-Item -LiteralPath $src -Destination $dst
                $copied++
                Write-Output "[COPY] $srcDisplay -> $dstDisplay"
            }
        }
    } catch {
        $errors++
        Write-Output "[ERROR] $dstDisplay : $($_.Exception.Message)"
    }
}

$whatifText = $WhatIf.ToString().ToLower()
$exitCode = if ($errors -gt 0) { 1 } else { 0 }
Write-Output "SUMMARY copied=$copied kept=$kept errors=$errors whatif=$whatifText exit=$exitCode"
exit $exitCode
