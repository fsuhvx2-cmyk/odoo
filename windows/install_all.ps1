#Requires -Version 5.1
<#
.SYNOPSIS
  Deploy Talaria files for Windows Odoo installer (no CLI module install).
  Copies addon + web + HTTPS, patches odoo.conf, shortcut, firewall.
  Install module Vallheim manually in Odoo Apps UI.

.EXAMPLE
  cd C:\talaria-windows-bundle
  Set-ExecutionPolicy -Scope Process Bypass
  .\install_all.ps1
#>
[CmdletBinding()]
param(
    [string]$BundleRoot = $PSScriptRoot,
    [string]$TalariaHome = "C:\Talaria",
    [string]$OdooRoot = "C:\Program Files\Odoo 18.0.20241229",
    [string]$DbName = "odoo",
    [string]$ConfPath = ""
)

$ErrorActionPreference = "Stop"
$OutputEncoding = [System.Text.Encoding]::UTF8

function Write-Step([string]$Msg) { Write-Host ""; Write-Host "=== $Msg ===" -ForegroundColor Cyan }
function Write-Ok([string]$Msg) { Write-Host "OK: $Msg" -ForegroundColor Green }
function Write-Warn2([string]$Msg) { Write-Host "WARN: $Msg" -ForegroundColor Yellow }

function Resolve-BundleRoot([string]$Start) {
    $candidates = @(
        $Start,
        (Join-Path $Start "talaria-windows-bundle"),
        (Split-Path $Start -Parent),
        (Join-Path (Split-Path $Start -Parent) "talaria-windows-bundle")
    )
    foreach ($c in $candidates) {
        if (-not $c) { continue }
        $probe = Join-Path $c "payload\addons\vallheim\__manifest__.py"
        if (Test-Path $probe) { return (Resolve-Path $c).Path }
    }
    return $null
}

function Find-OdooRoot([string]$Hint) {
    if ($Hint -and (Test-Path $Hint)) { return (Resolve-Path $Hint).Path }
    $patterns = @(
        (Join-Path $env:ProgramFiles "Odoo*"),
        (Join-Path ${env:ProgramFiles(x86)} "Odoo*")
    )
    foreach ($pattern in $patterns) {
        $dirs = Get-ChildItem -Path $pattern -Directory -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending
        foreach ($d in $dirs) {
            foreach ($rel in @("server\odoo-bin", "server\odoo.exe", "odoo-bin")) {
                if (Test-Path (Join-Path $d.FullName $rel)) { return $d.FullName }
            }
        }
    }
    return $null
}

function Read-ConfLines([string]$Path) {
    if (-not (Test-Path $Path)) { return @("[options]") }
    # Strip UTF-8 BOM - Odoo configparser rejects BOM before [options]
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $text = [System.Text.Encoding]::UTF8.GetString($bytes, 3, $bytes.Length - 3)
    } else {
        $text = [System.Text.Encoding]::UTF8.GetString($bytes)
    }
    return ($text -split "`r?`n")
}

function Write-ConfLines([string]$Path, [string[]]$Lines) {
    # UTF-8 WITHOUT BOM (PowerShell Set-Content -Encoding UTF8 adds BOM on WinPS 5.1)
    $text = ($Lines -join "`r`n") + "`r`n"
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($Path, $text, $utf8NoBom)
}

function Set-ConfValue([string]$Path, [string]$Key, [string]$Value) {
    $lines = @(Read-ConfLines $Path)
    $found = $false
    $out = foreach ($line in $lines) {
        if ($line -match ("^\s*" + [regex]::Escape($Key) + "\s*=")) {
            $found = $true
            "$Key = $Value"
        } else {
            $line
        }
    }
    if (-not $found) {
        if ($out -notcontains "[options]") { $out = @("[options]") + $out }
        $out += "$Key = $Value"
    }
    Write-ConfLines $Path $out
}

function Add-FirewallPort([int]$Port) {
    $name = "Talaria Odoo $Port"
    netsh advfirewall firewall delete rule name="$name" 2>$null | Out-Null
    $r = netsh advfirewall firewall add rule name="$name" dir=in action=allow protocol=TCP localport=$Port profile=any
    if ($LASTEXITCODE -ne 0) { throw "Firewall failed for TCP $Port : $r" }
    Write-Ok "Firewall TCP $Port"
}

# System Python for Talaria Control (prefer "py").
function Get-SystemPythonExe {
    foreach ($name in @("py", "python", "python3")) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Source) { return $cmd.Source }
    }
    return $null
}

# ---- resolve paths ----
Write-Step "Talaria install_all (deploy only - install module in Apps UI)"
Write-Host "Script dir: $PSScriptRoot"

$resolvedBundle = Resolve-BundleRoot $BundleRoot
if (-not $resolvedBundle) {
    throw @"
Cannot find module vallheim.
Looked under: $BundleRoot
Need folder with: payload\addons\vallheim\__manifest__.py
Extract the zip, then:
  cd <extracted>\talaria-windows-bundle
  .\install_all.ps1
"@
}
$BundleRoot = $resolvedBundle
Write-Ok "BundleRoot = $BundleRoot"

$OdooRoot = Find-OdooRoot $OdooRoot
if (-not $OdooRoot) {
    throw "Odoo not found. Pass -OdooRoot 'C:\Program Files\Odoo 18.0.XXXX'"
}
Write-Ok "OdooRoot = $OdooRoot"

$srcAddon = Join-Path $BundleRoot "payload\addons\vallheim"
$srcWeb = Join-Path $BundleRoot "payload\releases\web"
if (-not (Test-Path (Join-Path $srcWeb "index.html"))) {
    throw "Flutter web missing: $srcWeb\index.html"
}

# ---- copy files ----
Write-Step "Copy addon + web + https"
New-Item -ItemType Directory -Force -Path $TalariaHome | Out-Null
$destAddonRoot = Join-Path $TalariaHome "addons"
$destReleases = Join-Path $TalariaHome "releases"
$destAddon = Join-Path $destAddonRoot "vallheim"
$destWeb = Join-Path $destReleases "web"
$destHttps = Join-Path $TalariaHome "https"

New-Item -ItemType Directory -Force -Path $destAddonRoot, $destReleases, (Join-Path $destHttps "certs") | Out-Null

if (Test-Path $destAddon) { Remove-Item -Recurse -Force $destAddon }
if (Test-Path $destWeb) { Remove-Item -Recurse -Force $destWeb }
Copy-Item -Recurse -Force $srcAddon $destAddon
Copy-Item -Recurse -Force $srcWeb $destWeb
Write-Ok "Copied to $TalariaHome"

$srcProxy = Join-Path $BundleRoot "https\https_proxy.py"
$srcCert = Join-Path $BundleRoot "https\certs\cert.pem"
$srcKey = Join-Path $BundleRoot "https\certs\key.pem"
if (Test-Path $srcProxy) {
    Copy-Item -Force $srcProxy (Join-Path $destHttps "https_proxy.py")
}
if ((Test-Path $srcCert) -and (Test-Path $srcKey)) {
    Copy-Item -Force $srcCert (Join-Path $destHttps "certs\cert.pem")
    Copy-Item -Force $srcKey (Join-Path $destHttps "certs\key.pem")
    Write-Ok "HTTPS proxy + certs"
} else {
    Write-Warn2 "HTTPS certs missing - phone live camera needs https://IP:8443"
}

# ---- odoo.conf ----
Write-Step "Patch odoo.conf"
if (-not $ConfPath) {
    foreach ($g in @(
            (Join-Path $OdooRoot "server\odoo.conf"),
            (Join-Path $OdooRoot "odoo.conf"),
            (Join-Path $env:USERPROFILE "AppData\Local\Odoo\odoo.conf")
        )) {
        if (Test-Path $g) { $ConfPath = $g; break }
    }
}
if (-not $ConfPath) {
    $ConfPath = Join-Path $TalariaHome "odoo.conf"
    Write-ConfLines $ConfPath @(
        "[options]"
        "http_interface = 0.0.0.0"
        "http_port = 8069"
        "list_db = True"
    )
    Write-Warn2 "Created new conf $ConfPath - set db_user/db_password from Odoo installer"
}
Write-Host "Conf: $ConfPath"

$coreAddons = Join-Path $OdooRoot "server\odoo\addons"
if (-not (Test-Path $coreAddons)) { $coreAddons = Join-Path $OdooRoot "addons" }
$addonsPath = "$coreAddons,$destAddonRoot"

Set-ConfValue $ConfPath "http_interface" "0.0.0.0"
Set-ConfValue $ConfPath "http_port" "8069"
Set-ConfValue $ConfPath "list_db" "True"
Set-ConfValue $ConfPath "proxy_mode" "True"
Set-ConfValue $ConfPath "vallheim_releases_dir" $destReleases
Set-ConfValue $ConfPath "addons_path" $addonsPath

$confText = Get-Content -LiteralPath $ConfPath -Raw -Encoding UTF8
if ($confText -notmatch "vallheim_app_release_secret\s*=" -or $confText -match "CHANGE_ME") {
    $secret = -join ((48..57 + 65..90 + 97..122) | Get-Random -Count 40 | ForEach-Object { [char]$_ })
    Set-ConfValue $ConfPath "vallheim_app_release_secret" $secret
}
Write-Ok "addons_path includes $destAddonRoot"

# ---- state for Control ----
$state = @{
    odoo_root    = $OdooRoot
    conf_path    = $ConfPath
    talaria_home = $TalariaHome
    releases_dir = $destReleases
    addons_dir   = $destAddonRoot
    db_name      = $DbName
    http_port    = 8069
    https_port   = 8443
    https_dir    = $destHttps
    bundle_root  = $BundleRoot
}
$statePath = Join-Path $TalariaHome "talaria_state.json"
$state | ConvertTo-Json | Set-Content -LiteralPath $statePath -Encoding UTF8
Write-Ok "State: $statePath"
Write-Host "Skipped CLI module install (use Apps UI - more reliable on Windows)."

# ---- shortcut ----
Write-Step "Desktop shortcut"
$desktop = [Environment]::GetFolderPath("Desktop")
$lnkPath = Join-Path $desktop "Talaria.lnk"
$exe = Join-Path $BundleRoot "control\TalariaControl.exe"
$py = Join-Path $BundleRoot "control\talaria_control.py"
$workdir = Join-Path $BundleRoot "control"
$wshell = New-Object -ComObject WScript.Shell
$lnk = $wshell.CreateShortcut($lnkPath)
if (Test-Path $exe) {
    $lnk.TargetPath = $exe
    $lnk.WorkingDirectory = $workdir
    $lnk.Description = "Talaria Control"
} elseif (Test-Path $py) {
    $python = Get-SystemPythonExe
    if (-not $python) { throw "Neither 'py' nor 'python' in PATH. Install Python 3 for Talaria Control." }
    $lnk.TargetPath = $python
    $lnk.Arguments = "`"$py`""
    $lnk.WorkingDirectory = $workdir
    $lnk.Description = "Talaria Control"
    Write-Host "Shortcut uses: $python"
} else {
    throw "Missing control\TalariaControl.exe and control\talaria_control.py"
}
$lnk.IconLocation = "%SystemRoot%\System32\shell32.dll,13"
$lnk.Save()
Write-Ok "Shortcut: $lnkPath"

# ---- firewall ----
Write-Step "Firewall"
Add-FirewallPort 8069
Add-FirewallPort 8443

Write-Step "DONE"
Write-Host @"

NEXT (manual module install):
  1) Start Odoo (Talaria shortcut -> Start, or Windows service)
  2) Open http://127.0.0.1:8069
     - create DB once if needed (name: $DbName)
  3) Settings -> Activate developer mode
  4) Apps -> Update Apps List
  5) Remove 'Apps' filter, search Vallheim -> Install
  6) Phone: Talaria QR = https://<IP>:8443/app/ (accept cert once)
     Or Start in Control (starts HTTPS proxy too)

Odoo UI:  http://127.0.0.1:8069
App HTTPS: https://127.0.0.1:8443/app/
Addon on disk: $destAddon
"@
