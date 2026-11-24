#Requires -Version 5.1
# Install/update vallheim (Odoo container Python)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
$Db = "odoo"
if (Test-Path .env) {
    Get-Content .env | ForEach-Object {
        if ($_ -match '^\s*ODOO_DB\s*=\s*(.+)\s*$') { $Db = $Matches[1].Trim() }
    }
}
Write-Host "Installing vallheim on database: $Db"
docker compose up -d db
if ($LASTEXITCODE -ne 0) { throw "db start failed" }
docker compose run --rm odoo odoo -d $Db -i vallheim --stop-after-init
if ($LASTEXITCODE -ne 0) { throw "module install failed" }
Write-Host "OK. Bringing stack up..."
docker compose up -d
Write-Host "Done."
