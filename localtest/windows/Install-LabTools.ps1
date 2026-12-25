# Install-LabTools.ps1 - Werkzeuge auf dem Windows-11-Rechner einrichten (localtest.md 3.0)
# Aufruf in einer normalen PowerShell (nicht als Administrator noetig, ausser fuer OpenSSH).
#   .\Install-LabTools.ps1
[CmdletBinding()]
param(
    [string]$ToolDir = "$env:LOCALAPPDATA\cubbermine-lab\bin"
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\LabCommon.ps1"

Write-Host '== VMware Workstation'
Write-Host "  vmrun:          $(Get-VMwareTool 'vmrun.exe')"
Write-Host "  vdiskmanager:   $(Get-VMwareTool 'vmware-vdiskmanager.exe')"

Write-Host '== OpenSSH-Client'
if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) {
    throw 'ssh fehlt. Als Administrator: Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0'
}
$key = "$env:USERPROFILE\.ssh\id_ed25519"
if (-not (Test-Path $key)) {
    Write-Host '  erzeuge SSH-Schluessel (ohne Passphrase, nur fuer das Labor)'
    New-Item -ItemType Directory -Force "$env:USERPROFILE\.ssh" | Out-Null
    # ueber cmd, weil PowerShell 5.1 und 7 ein leeres Argument unterschiedlich weitergeben
    cmd /c "ssh-keygen -q -t ed25519 -f `"$key`" -N `"`" -C cubbermine-lab"
    if ($LASTEXITCODE -ne 0) { throw 'ssh-keygen ist fehlgeschlagen.' }
}
Write-Host "  oeffentlicher Schluessel: $key.pub"

Write-Host '== kubectl, helm, restic (winget)'
foreach ($id in 'Kubernetes.kubectl', 'Helm.Helm', 'restic.restic') {
    winget list --id $id -e --accept-source-agreements | Out-Null
    if ($LASTEXITCODE -ne 0) {
        winget install --id $id -e --silent --accept-package-agreements --accept-source-agreements
    } else { Write-Host "  $id ist installiert" }
}

Write-Host '== rest-server (restic-Ziel, Stellvertreter der Storage Box)'
New-Item -ItemType Directory -Force $ToolDir | Out-Null
if (-not (Test-Path "$ToolDir\rest-server.exe")) {
    $rel = Invoke-RestMethod 'https://api.github.com/repos/restic/rest-server/releases/latest'
    $asset = $rel.assets | Where-Object { $_.name -like '*windows_amd64.zip' } | Select-Object -First 1
    if (-not $asset) { throw 'Kein Windows-Paket von rest-server gefunden.' }
    $zip = Join-Path $env:TEMP $asset.name
    Invoke-WebRequest $asset.browser_download_url -OutFile $zip
    $tmp = Join-Path $env:TEMP 'rest-server-unpack'
    Expand-Archive $zip -DestinationPath $tmp -Force
    Get-ChildItem $tmp -Recurse -Filter rest-server.exe | Select-Object -First 1 | Copy-Item -Destination $ToolDir
    Write-Host "  rest-server $($rel.tag_name) nach $ToolDir"
} else { Write-Host '  rest-server ist vorhanden' }

Write-Host ''
Write-Host 'Fertig. Neue PowerShell oeffnen, damit kubectl/helm/restic im PATH sind.'
