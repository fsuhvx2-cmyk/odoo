#Requires -Version 5.1
# Start Talaria Docker stack. Run from docker\ or any cwd.
$ErrorActionPreference = "Stop"
$Root = $PSScriptRoot
Set-Location $Root
docker compose up -d
if ($LASTEXITCODE -ne 0) { throw "docker compose up failed" }

$TalariaHome = if ($env:TALARIA_HOME) { $env:TALARIA_HOME } else { "C:\Talaria" }
New-Item -ItemType Directory -Force -Path $TalariaHome | Out-Null
$state = @{
    backend      = "docker"
    compose_dir  = $Root
    http_port    = 8069
    https_port   = 8443
    talaria_home = $TalariaHome
}
$state | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $TalariaHome "talaria_state.json") -Encoding UTF8
Write-Host "state: $TalariaHome\talaria_state.json"

Write-Host ""
Write-Host "Odoo UI:  http://127.0.0.1:8069"
Write-Host "App HTTP: http://127.0.0.1:8069/app/"
Write-Host "App HTTPS (camera): https://127.0.0.1:8443/app/"
Write-Host "First time: create DB in browser, then .\install_module.ps1"
