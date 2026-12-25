# New-LabVMs.ps1 - VMs aus der Vorlage klonen, ausstatten und personalisieren (localtest.md 3.2)
#   .\New-LabVMs.ps1              alle aktivierten VMs aus LabConfig.ps1
#   .\New-LabVMs.ps1 -Name cm2    nur eine VM
# Die Klone starten mit der IP der Vorlage. Deshalb wird eine VM nach der anderen gestartet,
# personalisiert (neue IP, Hostname, machine-id, SSH-Host-Schluessel) und erst dann die naechste.
[CmdletBinding()]
param([string[]]$Name)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\LabCommon.ps1"

if (-not (Test-Path $Lab.Template)) { throw "Vorlage $($Lab.Template) nicht gefunden." }
if (Test-VmRunning $Lab.Template) { throw 'Die Vorlage laeuft. Bitte erst herunterfahren.' }

$vms = if ($Name) { $Name | ForEach-Object { Get-LabVM $_ } } else { Get-LabVMs }
$personalize = Get-VmScript 'cm-personalize.sh'
$vdisk = Get-VMwareTool 'vmware-vdiskmanager.exe'

foreach ($vm in $vms) {
    $vmx = Get-VmxPath $vm.Name
    Write-Host "== $($vm.Name) ($($vm.Role)): $($vm.Cpu) vCPU, $($vm.MemMB) MB, $($vm.Ip)"
    if (Test-Path $vmx) { Write-Host '  existiert schon - uebersprungen'; continue }

    New-Item -ItemType Directory -Force (Split-Path $vmx) | Out-Null
    Invoke-Vmrun clone $Lab.Template $vmx full "-cloneName=$($vm.Name)"

    Set-VmxValue $vmx 'numvcpus' $vm.Cpu
    Set-VmxValue $vmx 'cpuid.coresPerSocket' $vm.Cpu
    Set-VmxValue $vmx 'memsize' $vm.MemMB

    if ($vm.DataGB -gt 0) {
        # Zweite Platte fuer Longhorn am selben Controller wie die Systemplatte
        $vmxText = Get-Content -Raw $vmx
        $bus = 'scsi0'
        foreach ($b in 'nvme0', 'sata0', 'scsi0') {
            if ($vmxText -match ('(?m)^' + $b + ':0\.present\s*=\s*"TRUE"')) { $bus = $b; break }
        }
        $disk = Join-Path (Split-Path $vmx) 'longhorn.vmdk'
        & $vdisk -c -s "$($vm.DataGB)GB" -a lsilogic -t 0 $disk
        if ($LASTEXITCODE -ne 0) { throw "Platte $disk konnte nicht angelegt werden." }
        Set-VmxValue $vmx "${bus}:1.present" 'TRUE'
        Set-VmxValue $vmx "${bus}:1.fileName" 'longhorn.vmdk'
        Write-Host "  zweite Platte $($vm.DataGB) GB an ${bus}:1"
    }

    Invoke-Vmrun start $vmx nogui
    Wait-LabSsh $Lab.TemplateIp
    $args1 = "bash -s -- $($vm.Name) $($vm.Ip) $($Lab.Prefix) $($Lab.Gateway)"
    Invoke-LabSsh $Lab.TemplateIp $args1 -StdIn $personalize
    Wait-LabSsh $vm.Ip
    Write-Host "  $($vm.Name) ist unter $($vm.Ip) erreichbar"
}

Write-Host ''
Write-Host 'Fertig. Als Naechstes: .\Lab.ps1 -Action Save -Snapshot Basis'
