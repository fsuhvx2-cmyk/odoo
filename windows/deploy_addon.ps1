#Requires -Version 5.1
# Thin wrapper -> install_all.ps1 (deploy files only; module via Apps UI).
[CmdletBinding()]
param(
    [string]$BundleRoot = $PSScriptRoot,
    [string]$TalariaHome = "C:\Talaria",
    [string]$OdooRoot = "C:\Program Files\Odoo 18.0.20241229",
    [string]$ConfPath = "",
    [string]$DbName = "odoo"
)
$ErrorActionPreference = "Stop"
$here = $PSScriptRoot
& "$here\install_all.ps1" `
    -BundleRoot $BundleRoot `
    -TalariaHome $TalariaHome `
    -OdooRoot $OdooRoot `
    -ConfPath $ConfPath `
    -DbName $DbName
