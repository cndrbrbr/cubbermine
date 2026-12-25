# Install-LabK3s.ps1 - K3s in Variante A oder B installieren und Kubeconfig holen (localtest.md 3.4/3.5)
#   .\Install-LabK3s.ps1 -Variant A     drei kombinierte Server-Nodes mit eingebettetem etcd
#   .\Install-LabK3s.ps1 -Variant B     eine dedizierte Control Plane (cm0, sonst cm1) + Agents
# Voraussetzung: WireGuard laeuft (New-LabWireGuard.ps1), K3sVersion ist in LabConfig.ps1 gesetzt.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('A', 'B')][string]$Variant
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\LabCommon.ps1"

if (-not $Lab.K3sVersion) { throw 'K3sVersion in LabConfig.ps1 setzen (gleiche Version auf allen Nodes).' }
$install = Get-VmScript 'k3s-install.sh'
$vms = @(Get-LabVMs)

if ($Variant -eq 'A') {
    $servers = @($vms | Where-Object { $_.Name -ne 'cm0' })
    if ($servers.Count -ne 3) { throw 'Variante A braucht genau drei Server-Nodes (cm1-cm3).' }
    $first = $servers[0]; $agents = @()
    $joinServers = $servers[1..2]
} else {
    $first = $vms | Where-Object { $_.Name -eq 'cm0' } | Select-Object -First 1
    if (-not $first) { $first = $vms | Where-Object { $_.Name -eq 'cm1' } }
    $joinServers = @()
    $agents = @($vms | Where-Object { $_.Name -ne $first.Name })
}

function Install-Node($vm, [string]$Mode, [string]$Token) {
    $vars = "K3S_VERSION='$($Lab.K3sVersion)' K3S_TOKEN='$Token'"
    $cmd = "$vars bash -s -- $Mode $($vm.WgIp) $($vm.Ip) $($first.WgIp)"
    Write-Host "== $($vm.Name): $Mode"
    Invoke-LabSsh $vm.Ip $cmd -StdIn $install
}

$firstMode = if ($Variant -eq 'A') { 'first' } else { 'single' }
Install-Node $first $firstMode ''
$token = (Invoke-LabSsh $first.Ip 'cat /var/lib/rancher/k3s/server/node-token' | Select-Object -Last 1).Trim()

foreach ($vm in $joinServers) { Install-Node $vm 'join' $token }
foreach ($vm in $agents)      { Install-Node $vm 'agent' $token }

# Kubeconfig auf den Windows-Rechner holen, Adresse auf die VMware-IP der ersten Control Plane
$kubeDir = "$env:USERPROFILE\.kube"
New-Item -ItemType Directory -Force $kubeDir | Out-Null
$kc = Join-Path $kubeDir 'cubbermine-lab.yaml'
$raw = Invoke-LabSsh $first.Ip 'cat /etc/rancher/k3s/k3s.yaml'
$text = ($raw -join "`n") -replace 'https://127\.0\.0\.1:6443', "https://$($first.Ip):6443" -replace '(?m)^(\s*(?:- )?(?:name|cluster|user|current-context):)\s*default\s*$', '$1 cubbermine-lab'
[System.IO.File]::WriteAllText($kc, $text, (New-Object System.Text.UTF8Encoding $false))
$env:KUBECONFIG = $kc
Write-Host "Kubeconfig: $kc  (in neuen Fenstern: `$env:KUBECONFIG = '$kc')"

# Codefield-VM (cm3) fuer grosse Minecraft-Server sperren
kubectl wait --for=condition=Ready node --all --timeout=300s
kubectl label node cm3 cubbermine/groesse=klein --overwrite
kubectl taint node cm3 cubbermine/klein=true:NoSchedule --overwrite
kubectl get nodes -o wide
