#Requires -Version 5.1
# Admin PowerShell - open TCP 8069 (Odoo) + 8443 (HTTPS camera).
param(
    [int]$HttpPort = 8069,
    [int]$HttpsPort = 8443
)
$ErrorActionPreference = "Stop"

function Add-TalariaPort([int]$Port) {
    $name = "Talaria Odoo $Port"
    Write-Host "Firewall: allow inbound TCP $Port"
    netsh advfirewall firewall delete rule name="$name" 2>$null | Out-Null
    netsh advfirewall firewall add rule name="$name" dir=in action=allow protocol=TCP localport=$Port profile=any
    if ($LASTEXITCODE -ne 0) { throw "netsh failed for port $Port" }
}

Add-TalariaPort $HttpPort
Add-TalariaPort $HttpsPort
Write-Host "OK TCP $HttpPort + $HttpsPort"
