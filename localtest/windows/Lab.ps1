# Lab.ps1 - alle Labor-VMs gemeinsam steuern (localtest.md 4)
#   .\Lab.ps1 -Action Status
#   .\Lab.ps1 -Action Start | Stop
#   .\Lab.ps1 -Action Save   -Snapshot "vor T3"
#   .\Lab.ps1 -Action Revert -Snapshot "vor T3"
#   .\Lab.ps1 -Action List
#   .\Lab.ps1 -Action Stop -Name cm2 -Hard     (Ausfall eines Nodes simulieren, T3)
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Status', 'Start', 'Stop', 'Save', 'Revert', 'List', 'Delete')]
    [string]$Action,
    [string]$Snapshot,
    [string[]]$Name,
    [switch]$Hard
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\LabCommon.ps1"

$vms = if ($Name) { $Name | ForEach-Object { Get-LabVM $_ } } else { Get-LabVMs }
if ($Action -in 'Save', 'Revert', 'Delete' -and -not $Snapshot) { throw "-Snapshot fehlt." }

foreach ($vm in $vms) {
    $vmx = Get-VmxPath $vm.Name
    if (-not (Test-Path $vmx)) { Write-Warning "$($vm.Name): $vmx fehlt"; continue }
    switch ($Action) {
        'Status' {
            $state = if (Test-VmRunning $vmx) { 'laeuft' } else { 'aus' }
            '{0,-4} {1,-14} {2,-15} {3}' -f $vm.Name, $vm.Role, $vm.Ip, $state
        }
        'Start'  { if (-not (Test-VmRunning $vmx)) { Invoke-Vmrun start $vmx nogui; "$($vm.Name) gestartet" } }
        'Stop'   {
            if (Test-VmRunning $vmx) {
                $mode = if ($Hard) { 'hard' } else { 'soft' }
                Invoke-Vmrun stop $vmx $mode; "$($vm.Name) gestoppt ($mode)"
            }
        }
        'Save'   { Invoke-Vmrun snapshot $vmx $Snapshot; "$($vm.Name): Snapshot '$Snapshot' angelegt" }
        'Revert' {
            Invoke-Vmrun revertToSnapshot $vmx $Snapshot
            if (-not (Test-VmRunning $vmx)) { Invoke-Vmrun start $vmx nogui }
            "$($vm.Name): auf '$Snapshot' zurueckgesetzt"
        }
        'Delete' { Invoke-Vmrun deleteSnapshot $vmx $Snapshot; "$($vm.Name): Snapshot '$Snapshot' geloescht" }
        'List'   { "== $($vm.Name)"; Invoke-Vmrun listSnapshots $vmx }
    }
}
