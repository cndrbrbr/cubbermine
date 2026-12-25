# Start-LabResticServer.ps1 - restic-Ziel auf dem Windows-Rechner (Stellvertreter der Storage Box, localtest.md 3.8)
#   .\Start-LabResticServer.ps1              nur anhaengen (wie der Backup-Zugang der Nodes)
#   .\Start-LabResticServer.ps1 -AdminMode   ohne --append-only, nur zum Aufraeumen (forget --prune)
# Erreichbar nur im VMware-Netz: lauscht auf der VMnet8-Adresse des Rechners, Firewall-Regel nur fuer 192.168.50.0/24.
# Ohne Benutzerverwaltung (--no-auth): nur fuer das Labor.
[CmdletBinding()]
param(
    [switch]$AdminMode,
    [string]$ToolDir = "$env:LOCALAPPDATA\cubbermine-lab\bin"
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\LabCommon.ps1"

$exe = Join-Path $ToolDir 'rest-server.exe'
if (-not (Test-Path $exe)) { throw "rest-server fehlt, erst .\Install-LabTools.ps1 ausfuehren." }
if (-not (Get-NetIPAddress -IPAddress $Lab.HostIp -ErrorAction SilentlyContinue)) {
    throw "Der Rechner hat die Adresse $($Lab.HostIp) nicht. VMnet8 im Virtual Network Editor pruefen (localtest.md 3.1)."
}

$rule = 'Cubbermine-Labor restic'
if (-not (Get-NetFirewallRule -DisplayName $rule -ErrorAction SilentlyContinue)) {
    Write-Host "Firewall-Regel '$rule' anlegen (braucht Administratorrechte) ..."
    $netsh = "New-NetFirewallRule -DisplayName '$rule' -Direction Inbound -Protocol TCP -LocalPort $($Lab.ResticPort) " +
             "-RemoteAddress 192.168.50.0/24 -Program '$exe' -Action Allow"
    Start-Process powershell -Verb RunAs -Wait -ArgumentList '-NoProfile', '-Command', $netsh
}

New-Item -ItemType Directory -Force $Lab.ResticPath | Out-Null
$argsList = @('--path', $Lab.ResticPath, '--listen', "$($Lab.HostIp):$($Lab.ResticPort)", '--no-auth')
if (-not $AdminMode) { $argsList += '--append-only' }
Write-Host "rest-server: $($argsList -join ' ')"
Write-Host "Repository-Adresse fuer die VMs: rest:http://$($Lab.HostIp):$($Lab.ResticPort)/<name>"
& $exe @argsList
