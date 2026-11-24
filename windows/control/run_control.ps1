#Requires -Version 5.1
# Dev launch of Talaria Control. Prefers "py" over "python".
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
& $python -m pip install -q -r requirements.txt
& $python talaria_control.py
