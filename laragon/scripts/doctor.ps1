<#
.SYNOPSIS
  Read-only audit of a Laragon install. Reports what is actually true on this
  machine rather than what the documentation claims.

.DESCRIPTION
  Checks install root, PHP wiring (web vs CLI), version-pinned paths that have
  rotted, listening services, vhosts and their document roots, and tool
  provenance. Makes no changes. Never prints secrets from usr\laragon.ini.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File doctor.ps1
  powershell -ExecutionPolicy Bypass -File doctor.ps1 -Root D:\laragon
#>
[CmdletBinding()]
param([string]$Root)

$script:Fails = 0
$script:Warns = 0

function Section($t) {
    Write-Host ""
    Write-Host $t -ForegroundColor Cyan
    Write-Host ('-' * $t.Length) -ForegroundColor DarkGray
}
function Ok   ($m) { Write-Host "  OK    " -ForegroundColor Green  -NoNewline; Write-Host $m }
function Warn ($m) { $script:Warns++; Write-Host "  WARN  " -ForegroundColor Yellow -NoNewline; Write-Host $m }
function Fail ($m) { $script:Fails++; Write-Host "  FAIL  " -ForegroundColor Red    -NoNewline; Write-Host $m }
function Info ($m) { Write-Host "        $m" -ForegroundColor DarkGray }

# ---------------------------------------------------------------- install root
Section "Install root"
if (-not $Root) { $Root = $env:laragon_root }
if (-not $Root) {
    $Root = "C:\laragon"
    Warn "laragon_root env var is not set - falling back to $Root"
    Info "Laragon exports it only inside its own terminal. Do not rely on it in scripts."
} else {
    Ok "resolved to $Root"
}

if (-not (Test-Path (Join-Path $Root 'laragon.exe'))) {
    Fail "laragon.exe not found under $Root - wrong root, aborting"
    exit 1
}
Ok "laragon.exe present"

$versionFile = Join-Path $Root 'VERSION.txt'
if (Test-Path $versionFile) {
    $ver = (Get-Content $versionFile -Raw).Trim() -replace '\r?\n', '  '
    Info $ver
}

# ------------------------------------------------------------------ PHP wiring
Section "PHP wiring"
$phpDir = Join-Path $Root 'bin\php'
if (Test-Path $phpDir) {
    $installed = @(Get-ChildItem $phpDir -Directory | Select-Object -ExpandProperty Name)
    Ok "$($installed.Count) PHP build(s) installed"
    $installed | ForEach-Object { Info $_ }
} else {
    Fail "no bin\php directory"
}

$fcgid = Join-Path $Root 'etc\apache2\fcgid.conf'
$webPhp = $null
if (Test-Path $fcgid) {
    $raw = Get-Content $fcgid -Raw

    if ($raw -match 'FcgidWrapper\s+"([^"]+)"') {
        $wrapper = $matches[1]
        if (Test-Path $wrapper) {
            Ok "Apache PHP: $wrapper"
        } else {
            Fail "Apache PHP wrapper missing on disk: $wrapper"
        }
        $webPhp = Split-Path (Split-Path $wrapper -Parent) -Leaf
    } else {
        Warn "no FcgidWrapper directive in fcgid.conf"
    }

    # FcgidWrapper and FcgidInitialEnv PATH must name the same build.
    if ($raw -match 'FcgidInitialEnv\s+PATH\s+"([^"]+)"') {
        $envFirst = ($matches[1] -split ';')[0]
        $envVer = Split-Path $envFirst -Leaf
        if ($webPhp -and $envVer -ne $webPhp) {
            Fail "fcgid.conf disagrees with itself: wrapper=$webPhp but PATH=$envVer"
        } elseif ($webPhp) {
            Ok "fcgid.conf internally consistent"
        }
        if (-not (Test-Path $envFirst)) {
            Fail "FcgidInitialEnv PATH entry missing on disk: $envFirst"
        }
    }
} else {
    Warn "etc\apache2\fcgid.conf not found (nginx-primary install?)"
}

$cli = Get-Command php -ErrorAction SilentlyContinue
if ($cli) {
    $cliVer = Split-Path (Split-Path $cli.Source -Parent) -Leaf
    Ok "CLI PHP:    $($cli.Source)"
    if ($webPhp -and $cliVer -ne $webPhp) {
        Warn "CLI PHP ($cliVer) differs from Apache PHP ($webPhp)"
        Info "Classic cause of 'works in the browser, fails in artisan or wp-cli'."
    } elseif ($webPhp) {
        Ok "CLI and Apache agree on $webPhp"
    }
} else {
    Warn "no php on PATH"
}

# ----------------------------------------------------- version-pinned path rot
Section "Version-pinned paths"
$pinned = @{}
if ($webPhp) {
    $ini = Join-Path (Join-Path $phpDir $webPhp) 'php.ini'
    if (Test-Path $ini) {
        Select-String -Path $ini -Pattern '^\s*sendmail_path\s*=' | ForEach-Object {
            if ($_.Line -match '"([^"]+\.exe)') { $pinned['php.ini sendmail_path'] = $matches[1] }
        }
    }
}
if ($pinned.Count -eq 0) {
    Info "none detected outside fcgid.conf"
}
foreach ($k in $pinned.Keys) {
    if (Test-Path $pinned[$k]) {
        Ok "$k -> $($pinned[$k])"
    } else {
        Fail "$k points at a missing binary: $($pinned[$k])"
    }
}
Info "IDE settings, injected terminal PATH and CI configs also pin these paths."
Info "This script cannot see those - audit them separately."

# -------------------------------------------------------------------- services
Section "Listening services"
$expect = [ordered]@{
    80    = 'web'
    443   = 'web TLS'
    1025  = 'Mailpit SMTP'
    3306  = 'MySQL'
    5432  = 'PostgreSQL'
    6379  = 'Redis'
    8025  = 'Mailpit UI'
    11211 = 'Memcached'
}
$listen = @{}
try {
    Get-NetTCPConnection -State Listen -ErrorAction Stop | ForEach-Object {
        $listen[[int]$_.LocalPort] = $_.OwningProcess
    }
} catch {
    netstat -ano | Select-String 'LISTENING' | ForEach-Object {
        if ($_ -match ':(\d+)\s+\S+\s+LISTENING\s+(\d+)') { $listen[[int]$matches[1]] = $matches[2] }
    }
}
foreach ($p in $expect.Keys) {
    if ($listen.ContainsKey([int]$p)) {
        $proc = (Get-Process -Id $listen[[int]$p] -ErrorAction SilentlyContinue).ProcessName
        Ok ("{0,-6} {1,-14} {2}" -f $p, $expect[$p], $proc)
    } else {
        Info ("{0,-6} {1,-14} not listening" -f $p, $expect[$p])
    }
}
if (-not $listen.ContainsKey(80)) {
    Warn "nothing on port 80 - .test sites will not resolve"
}

# ---------------------------------------------------------------------- vhosts
Section "Vhosts and document roots"
$sitesEnabled = Join-Path $Root 'etc\apache2\sites-enabled'
if (Test-Path $sitesEnabled) {
    $confs = @(Get-ChildItem $sitesEnabled -Filter *.conf)
    Ok "$($confs.Count) vhost file(s)"
    foreach ($c in $confs) {
        $t = Get-Content $c.FullName -Raw
        if ($t -match 'DocumentRoot\s+"([^"]+)"') {
            $dr = $matches[1]
            if (Test-Path $dr) {
                Info "$($c.Name) -> $dr"
            } else {
                Fail "$($c.Name) -> DocumentRoot does not exist: $dr"
            }
        }
    }
    Info "auto.*.conf files are regenerated - customise in a separate non-auto file."
} else {
    Info "no Apache sites-enabled (nginx-primary?)"
}

# -------------------------------------------------------- configured doc roots
Section "Configured document roots"
$iniFile = Join-Path $Root 'usr\laragon.ini'
if (Test-Path $iniFile) {
    # Read only this one key. The file also holds third-party tokens.
    $line = Select-String -Path $iniFile -Pattern '^DocumentRootList=' | Select-Object -First 1
    if ($line) {
        ($line.Line -replace '^DocumentRootList=', '') -split '\|' |
            Where-Object { $_ } |
            ForEach-Object {
                if (Test-Path $_) { Ok $_ } else { Fail "configured document root missing: $_" }
            }
    } else {
        Info "no DocumentRootList key"
    }
    Info "usr\laragon.ini stores third-party tokens - never paste it wholesale."
} else {
    Warn "usr\laragon.ini not found"
}

# ------------------------------------------------------------------ provenance
Section "Tool provenance"
$pkg = Join-Path $Root 'usr\packages.conf'
if (Test-Path $pkg) {
    $catalog = @(Select-String -Path $pkg -Pattern '^\*?([A-Za-z0-9._-]+)=' |
                 ForEach-Object { $_.Matches[0].Groups[1].Value })
    Ok "$($catalog.Count) package(s) in the quick-add catalog"
} else {
    Warn "usr\packages.conf not found"
}
$binDirs = @(Get-ChildItem (Join-Path $Root 'bin') -Directory -ErrorAction SilentlyContinue |
             Select-Object -ExpandProperty Name)
Info "bin\ contains: $($binDirs -join ', ')"
Info "Catalog membership does not imply installed; absence does not imply unavailable."
Info "Hand-installed tools (commonly wp-cli) appear in neither list."

# --------------------------------------------------------------------- summary
Write-Host ""
if ($script:Fails -gt 0) {
    Write-Host "$($script:Fails) failure(s), $($script:Warns) warning(s)" -ForegroundColor Red
} elseif ($script:Warns -gt 0) {
    Write-Host "0 failures, $($script:Warns) warning(s)" -ForegroundColor Yellow
} else {
    Write-Host "All checks passed." -ForegroundColor Green
}
exit ([int]($script:Fails -gt 0))
