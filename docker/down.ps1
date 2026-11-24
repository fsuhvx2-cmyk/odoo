#Requires -Version 5.1
# Stop containers; named volumes keep DB/filestore
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
docker compose down
if ($LASTEXITCODE -ne 0) { throw "docker compose down failed" }
Write-Host "stopped (volumes preserved)"
