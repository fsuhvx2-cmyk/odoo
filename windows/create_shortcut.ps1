#Requires -Version 5.1
# Desktop shortcut "Talaria" -> Control (ASCII only). Prefers "py" over "python".
param(
    [string]$BundleRoot = $PSScriptRoot,
    [string]$TalariaHome = "C:\Talaria"
)
$ErrorActionPreference = "Stop"

function Resolve-BundleRoot([string]$Start) {
    foreach ($c in @($Start, (Join-Path $Start "talaria-windows-bundle"))) {
        $pyFile = Join-Path $c "control\talaria_control.py"
        $exe = Join-Path $c "control\TalariaControl.exe"
        if ((Test-Path $pyFile) -or (Test-Path $exe)) { return (Resolve-Path $c).Path }
    }
    return $Start
}

function Get-SystemPythonExe {
    foreach ($name in @("py", "python", "python3")) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Source) { return $cmd.Source }
    }
    return $null
}

$BundleRoot = Resolve-BundleRoot $BundleRoot
$desktop = [Environment]::GetFolderPath("Desktop")
$lnkPath = Join-Path $desktop "Talaria.lnk"
$exe = Join-Path $BundleRoot "control\TalariaControl.exe"
$pyFile = Join-Path $BundleRoot "control\talaria_control.py"
$workdir = Join-Path $BundleRoot "control"

$shell = New-Object -ComObject WScript.Shell
$lnk = $shell.CreateShortcut($lnkPath)

if (Test-Path $exe) {
    $lnk.TargetPath = $exe
    $lnk.WorkingDirectory = $workdir
    $lnk.Description = "Talaria Control"
} elseif (Test-Path $pyFile) {
    $python = Get-SystemPythonExe
    if (-not $python) { throw "Neither 'py' nor 'python' found in PATH" }
    $lnk.TargetPath = $python
    $lnk.Arguments = "`"$pyFile`""
    $lnk.WorkingDirectory = $workdir
    $lnk.Description = "Talaria Control"
    Write-Host "Shortcut uses: $python"
} else {
    throw "Missing control files under $BundleRoot\control"
}

$lnk.IconLocation = "%SystemRoot%\System32\shell32.dll,13"
$lnk.Save()
New-Item -ItemType Directory -Force -Path $TalariaHome | Out-Null
Write-Host "Shortcut: $lnkPath"
