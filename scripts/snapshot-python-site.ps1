# snapshot-python-site.ps1 --- снимок отрендеренных страниц Python/Flask-версии (E4)
#
# Реализация контракта docs/tasks/ne-lisp-port.md, разделы 5.2 и 10:
#   1. Запускает python app.py (FLASK_HOST/FLASK_PORT/FLASK_DEBUG).
#   2. Ждёт GET / -> 200 не дольше -TimeoutSec.
#   3. Сохраняет тела ответов /, /events, /studio байт-в-байт в
#      native/static/pages/<slug>.html.
#   4. Собирает локальные URL из src/href/srcset трёх снимков, копирует файлы
#      из static/ в native/static/public/ и пишет snapshot-manifest.txt.
#   5. Внешние URL допускаются только из whitelist раздела 10.
#
# Коды: 0 + строка SNAPSHOT OK при успехе; 1 + строка SNAPSHOT FAIL: <причина>.
# Снимки не публикуются при любом FAIL: сборка идёт в staging и переносится
# в целевые каталоги только после полной проверки.

[CmdletBinding()]
param(
    [int]$SnapshotPort = 5099,
    [string]$SourceDir = "legacy/python-site",
    [int]$TimeoutSec = 30
)

$ErrorActionPreference = "Stop"

# Корень репозитория --- каталог на уровень выше scripts/.
# $PSCommandPath пуст при запуске через scriptblock/IEX (обход policy), поэтому
# предусмотрен откат на текущий каталог.
$RepoRoot = if ($PSScriptRoot) {
    Split-Path -Parent $PSScriptRoot
} elseif ($PSCommandPath) {
    Split-Path -Parent (Split-Path -Parent $PSCommandPath)
} else {
    (Get-Location).Path
}
$SourceFull = if ([System.IO.Path]::IsPathRooted($SourceDir)) {
    $SourceDir
} else {
    Join-Path $RepoRoot $SourceDir
}
$PagesDir = Join-Path $RepoRoot "native/static/pages"
$PublicDir = Join-Path $RepoRoot "native/static/public"
$ManifestFile = Join-Path $RepoRoot "native/static/snapshot-manifest.txt"

# Whitelist внешних URL --- раздел 10 контракта (таблица 4 префиксов).
# Не расширяется: любое изменение --- только правкой docs режимом spec.
$GoogleMapsPrefix = "https://www.google.com/maps?"
$GoogleMapsBase   = "https://www.google.com/maps?q=55.7881024,37.5839889"
$VkUrl            = "https://vk.com/nativeevents"
$TelegramUrl      = "https://t.me/nativeeventsmoscow"
$SvgNamespaceUrl  = "http://www.w3.org/2000/svg"

$Slugs = @("index", "events", "studio")

$script:Failures = New-Object System.Collections.Generic.List[string]

function Add-Failure([string]$message) {
    $script:Failures.Add($message) | Out-Null
}

function Write-Utf8NoBom([string]$path, [byte[]]$bytes) {
    $dir = Split-Path -Parent $path
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [System.IO.File]::WriteAllBytes($path, $bytes)
}

function Get-HtmlAttributeValues([string]$html, [string]$attribute) {
    $pattern = "$attribute\s*=\s*(`"([^`"]*)`"|'([^']*)')"
    $values = @()
    foreach ($m in [regex]::Matches($html, $pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
        $value = if ($m.Groups[2].Success) { $m.Groups[2].Value } else { $m.Groups[3].Value }
        $values += $value
    }
    return $values
}

function Expand-Srcset([string]$value) {
    # srcset: "url1 1x, url2 2x" --- берём URL-часть каждого кандидата.
    $result = @()
    foreach ($candidate in ($value -split ",")) {
        $trimmed = $candidate.Trim()
        if ($trimmed -ne "") {
            $result += ($trimmed -split "\s+")[0]
        }
    }
    return $result
}

function Test-External([string]$url) {
    return ($url -match "^https?://")
}

# Проверка одного внешнего URL по правилам 1-3 раздела 10.
# Возврат $null --- URL разрешён; иначе --- описание нарушения (для FAIL).
function Get-UrlViolation([string]$url) {
    # Правило 1: google-maps --- точная базовая часть + параметр output=embed.
    if ($url.StartsWith($GoogleMapsPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        $hasBase = $url.IndexOf($GoogleMapsBase, [System.StringComparison]::OrdinalIgnoreCase) -eq 0
        $hasOutput = $url -match "(^|[?&])output=embed(&|$)"
        if ($hasBase -and $hasOutput) { return $null }
        return "rule 1: maps requires base q=55.7881024,37.5839889 and output=embed"
    }
    # Правила 2-3: только два конкретных адреса соцссылок, полное совпадение.
    if ($url -ieq $VkUrl) { return $null }
    if ($url -ieq $TelegramUrl) { return $null }
    # Правило 3: www.w3.org допустим только как значение xmlns (снимается до скана).
    if ($url -ieq $SvgNamespaceUrl) {
        return "rule 3: www.w3.org allowed only as xmlns attribute value"
    }
    # Правило 6: прочие внешние ресурсы --- нарушение.
    return "rule 6: URL not in whitelist table"
}

# Локальные URL, на которые ссылается снимок, в формах /static/... или
# литеральных /images/, /css/, /js/. Возвращает пару (url, relative-path)
# относительно каталога static/.
function Get-StaticReferences([string]$html) {
    $refs = New-Object System.Collections.Generic.List[object]
    $rawValues = @()
    $rawValues += Get-HtmlAttributeValues $html "src"
    $rawValues += Get-HtmlAttributeValues $html "href"
    foreach ($srcset in (Get-HtmlAttributeValues $html "srcset")) {
        $rawValues += Expand-Srcset $srcset
    }

    foreach ($raw in $rawValues) {
        $value = $raw.Trim()
        if ($value -eq "") { continue }
        if ($value -match "^(#|data:|tel:|mailto:|javascript:)") { continue }
        if (Test-External $value) { continue }

        # Отрезаем query и fragment, декодируем %XX.
        $path = $value
        $cut = $path.IndexOfAny([char[]]@("?", "#"))
        if ($cut -ge 0) { $path = $path.Substring(0, $cut) }
        $path = [System.Uri]::UnescapeDataString($path)

        if (-not $path.StartsWith("/")) { continue }

        $relative = $null
        if ($path.StartsWith("/static/")) {
            $relative = $path.Substring("/static/".Length)
        } elseif ($path.StartsWith("/images/") -or
                  $path.StartsWith("/css/") -or
                  $path.StartsWith("/js/")) {
            $relative = $path.Substring(1)
        }

        if ($null -ne $relative -and $relative -ne "") {
            $refs.Add([pscustomobject]@{ Url = $path; Relative = $relative }) | Out-Null
        }
    }
    return $refs
}

# --- Префлайт: каталоги поставки ---
if (-not (Test-Path $SourceFull)) {
    Write-Host "SNAPSHOT FAIL: source dir not found $SourceFull"
    exit 1
}
$TemplatesDir = Join-Path $SourceFull "templates"
$StaticDir = Join-Path $SourceFull "static"
if (-not (Test-Path $TemplatesDir)) {
    Write-Host "SNAPSHOT FAIL: templates/ missing in $SourceFull"
    exit 1
}
if (-not (Test-Path $StaticDir)) {
    Write-Host "SNAPSHOT FAIL: static/ missing in $SourceFull"
    exit 1
}

$StagingRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("ne-snapshot-" + [guid]::NewGuid().ToString("N"))
$StagingPages = Join-Path $StagingRoot "pages"
$StagingPublic = Join-Path $StagingRoot "public"
New-Item -ItemType Directory -Path $StagingPages, $StagingPublic -Force | Out-Null

$proc = $null
$exitCode = 1

try {
    $cmdLine = "set FLASK_HOST=127.0.0.1&&set FLASK_PORT=$SnapshotPort&&set FLASK_DEBUG=0&&python app.py"
    $proc = Start-Process -FilePath "cmd.exe" `
        -ArgumentList "/c", $cmdLine `
        -WorkingDirectory $SourceFull `
        -PassThru -WindowStyle Hidden

    # --- Ожидание готовности GET / -> 200 ---
    $base = "http://127.0.0.1:$SnapshotPort"
    $ready = $false
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        if ($proc.HasExited) { break }
        try {
            $resp = Invoke-WebRequest -Uri "$base/" -UseBasicParsing -TimeoutSec 5 -ErrorAction Stop
            if ($resp.StatusCode -eq 200) { $ready = $true; break }
        } catch {
            Start-Sleep -Milliseconds 300
        }
    }
    if (-not $ready) {
        Add-Failure "server not ready http://127.0.0.1:$SnapshotPort within ${TimeoutSec}s"
        throw "not-ready"
    }

    # --- Снимки страниц: тело без изменений ---
    $snapshots = @{}
    foreach ($slug in $Slugs) {
        $url = if ($slug -eq "index") { "$base/" } else { "$base/$slug" }
        try {
            $pageResp = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 10 -ErrorAction Stop
        } catch {
            Add-Failure "GET $url failed: $($_.Exception.Message)"
            continue
        }
        if ($pageResp.StatusCode -ne 200) {
            Add-Failure "GET $url -> $($pageResp.StatusCode)"
            continue
        }
        # RawContentStream даёт точные байты тела без перекодировки.
        $stream = $pageResp.RawContentStream
        $stream.Position = 0
        $buffer = New-Object byte[] $stream.Length
        [void]$stream.Read($buffer, 0, $buffer.Length)
        Write-Utf8NoBom (Join-Path $StagingPages "$slug.html") $buffer

        $html = [System.Text.Encoding]::UTF8.GetString($buffer)
        $snapshots[$slug] = $html
    }

    # --- Внешние URL: только whitelist раздела 10 (правила 1-6) ---
    foreach ($slug in $snapshots.Keys) {
        $html = $snapshots[$slug]
        # Нормализация HTML-entities: autoescape Flask превращает & в &.
        # Декодируем дважды --- на случай повторного экранирования.
        $normalized = [System.Net.WebUtility]::HtmlDecode($html)
        $normalized = [System.Net.WebUtility]::HtmlDecode($normalized)

        # Правило 3: снимаем w3.org ТОЛЬКО в позиции значения атрибута xmlns.
        # Иные вхождения (href/src/xlink:href) остаются и будут отмечены.
        $scanTarget = [regex]::Replace(
            $normalized,
            "xmlns\s*=\s*(`"http://www\.w3\.org/2000/svg`"|'http://www\.w3\.org/2000/svg')",
            "",
            [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)

        foreach ($m in [regex]::Matches($scanTarget, "https?://[^\s`"'<>\)]+")) {
            $url = $m.Value
            $violation = Get-UrlViolation $url
            if ($null -ne $violation) {
                Add-Failure "external $url ($violation; $slug.html)"
            }
        }
    }

    # --- Локальные ассеты: копирование по относительному пути ---
    $manifest = New-Object System.Collections.Generic.List[string]
    $seen = @{}
    foreach ($slug in $snapshots.Keys) {
        foreach ($ref in (Get-StaticReferences $snapshots[$slug])) {
            if ($seen.ContainsKey($ref.Url)) { continue }
            $seen[$ref.Url] = $true

            $sourcePath = Join-Path $StaticDir $ref.Relative
            if (-not (Test-Path $sourcePath -PathType Leaf)) {
                Add-Failure "missing $($ref.Url)"
                continue
            }
            $targetPath = Join-Path $StagingPublic $ref.Relative
            $targetDir = Split-Path -Parent $targetPath
            if (-not (Test-Path $targetDir)) { New-Item -ItemType Directory -Path $targetDir -Force | Out-Null }
            Copy-Item -Path $sourcePath -Destination $targetPath -Force

            $hash = (Get-FileHash -Path $sourcePath -Algorithm SHA256).Hash.ToLowerInvariant()
            $size = (Get-Item $sourcePath).Length
            $manifest.Add("$($ref.Url) $size $hash") | Out-Null
        }
    }

    if ($script:Failures.Count -gt 0) { throw "collect-failures" }

    # --- Публикация: перезапись целевых каталогов целиком (идемпотентно) ---
    foreach ($target in @($PagesDir, $PublicDir)) {
        if (Test-Path $target) { Remove-Item -Path $target -Recurse -Force }
        New-Item -ItemType Directory -Path $target -Force | Out-Null
    }
    Copy-Item -Path (Join-Path $StagingPages "*") -Destination $PagesDir -Recurse -Force
    Copy-Item -Path (Join-Path $StagingPublic "*") -Destination $PublicDir -Recurse -Force

    $manifest | Sort-Object | Set-Content -Path $ManifestFile -Encoding UTF8

    $exitCode = 0
} catch {
    if ($script:Failures.Count -eq 0) {
        Add-Failure $_.Exception.Message
    }
    $exitCode = 1
} finally {
    # --- Остановка Flask в любом случае ---
    if ($null -ne $proc -and -not $proc.HasExited) {
        & taskkill.exe /PID $proc.Id /T /F 2>$null | Out-Null
    }
    if (Test-Path $StagingRoot) {
        Remove-Item -Path $StagingRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

if ($exitCode -eq 0) {
    Write-Host "SNAPSHOT OK"
    exit 0
} else {
    $unique = $script:Failures | Select-Object -Unique
    foreach ($failure in $unique) {
        Write-Host "SNAPSHOT FAIL: $failure"
    }
    exit 1
}
