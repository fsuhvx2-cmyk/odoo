#Requires -Version 5.1
# Build TalariaControl.exe. Prefers "py" over "python".
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

function Get-PythonExe {
    foreach ($name in @("py", "python", "python3")) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Source) { return $cmd.Source }
    }
    throw "Neither 'py' nor 'python' found in PATH"
}

$python = Get-PythonExe
& $python -m pip install -r requirements.txt pyinstaller
& $python -m PyInstaller --noconfirm --windowed --onefile `
    --name TalariaControl `
    --hidden-import qrcode `
    --hidden-import PIL `
    talaria_control.py
