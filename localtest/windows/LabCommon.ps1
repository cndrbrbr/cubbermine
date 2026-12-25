# LabCommon.ps1 - gemeinsame Funktionen der Lab-Skripte (wird per Dot-Sourcing geladen)

. "$PSScriptRoot\LabConfig.ps1"

# Skripte gehen per Standardeingabe an ssh; ohne UTF-8 ersetzt Windows PowerShell 5.1 Sonderzeichen.
$OutputEncoding = New-Object System.Text.UTF8Encoding $false

function Get-LabVMs {
    $Lab.VMs | Where-Object { $_.Enabled }
}

function Get-LabVM([string]$Name) {
    $vm = $Lab.VMs | Where-Object { $_.Name -eq $Name }
    if (-not $vm) { throw "VM '$Name' steht nicht in LabConfig.ps1." }
    $vm
}

function Get-VmxPath([string]$Name) {
    Join-Path $Lab.VmRoot "$Name\$Name.vmx"
}

function Get-VMwareTool([string]$Exe) {
    $candidates = @(
        "${env:ProgramFiles(x86)}\VMware\VMware Workstation\$Exe",
        "$env:ProgramFiles\VMware\VMware Workstation\$Exe"
    )
    foreach ($c in $candidates) { if (Test-Path $c) { return $c } }
    throw "$Exe nicht gefunden. Ist VMware Workstation installiert?"
}

function Invoke-Vmrun {
    $vmrun = Get-VMwareTool 'vmrun.exe'
    & $vmrun -T ws @args
    if ($LASTEXITCODE -ne 0) { throw "vmrun $($args -join ' ') ist fehlgeschlagen (Exit $LASTEXITCODE)." }
}

function Test-VmRunning([string]$Vmx) {
    $vmrun = Get-VMwareTool 'vmrun.exe'
    $running = & $vmrun -T ws list
    [bool]($running | Where-Object { $_ -ieq $Vmx })
}

# Nur fuer das Labor: Host-Schluessel der VMs werden nicht geprueft, weil sie sich beim
# Personalisieren und nach jedem Zuruecksetzen auf einen Snapshot aendern koennen.
$SshOpts = @('-o', 'BatchMode=yes', '-o', 'ConnectTimeout=5',
             '-o', 'StrictHostKeyChecking=no', '-o', 'UserKnownHostsFile=NUL', '-o', 'LogLevel=ERROR')

function Invoke-LabSsh([string]$Ip, [string]$Command, [string]$StdIn) {
    if ($PSBoundParameters.ContainsKey('StdIn')) {
        # Windows-Zeilenenden entfernen, sonst scheitert bash an "\r"
        ($StdIn -replace "`r", '') | ssh @SshOpts "root@$Ip" $Command
    } else {
        ssh @SshOpts "root@$Ip" $Command
    }
    if ($LASTEXITCODE -ne 0) { throw "ssh root@$Ip '$Command' ist fehlgeschlagen (Exit $LASTEXITCODE)." }
}

function Wait-LabSsh([string]$Ip, [int]$TimeoutSec = 300) {
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    Write-Host "  warte auf SSH bei $Ip ..." -NoNewline
    # In Windows PowerShell 5.1 wird umgeleitetes stderr bei 'Stop' zum Abbruch
    $ErrorActionPreference = 'Continue'
    while ((Get-Date) -lt $deadline) {
        ssh @SshOpts "root@$Ip" true 2>$null
        if ($LASTEXITCODE -eq 0) { Write-Host ' ok'; return }
        Start-Sleep -Seconds 3
        Write-Host '.' -NoNewline
    }
    throw "SSH bei $Ip nach $TimeoutSec s nicht erreichbar."
}

# Einen Eintrag in einer .vmx-Datei setzen (vorhandene Zeile ersetzen oder anhaengen)
function Set-VmxValue([string]$Vmx, [string]$Key, [string]$Value) {
    $pattern = '^\s*' + [regex]::Escape($Key) + '\s*='
    $lines = @(Get-Content -LiteralPath $Vmx | Where-Object { $_ -notmatch $pattern })
    $lines += "$Key = `"$Value`""
    [System.IO.File]::WriteAllLines($Vmx, $lines, (New-Object System.Text.UTF8Encoding $false))
}

function Get-VmScript([string]$Name) {
    Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot "..\vm\$Name")
}
