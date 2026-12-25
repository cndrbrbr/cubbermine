# New-LabWireGuard.ps1 - WireGuard-Vollvermaschung zwischen allen aktivierten VMs (localtest.md 3.3)
# Jede VM erzeugt ihren privaten Schluessel selbst; nur die oeffentlichen Schluessel kommen
# auf den Windows-Rechner. Danach prueft jede VM per ping alle anderen ueber wg0.
#   .\New-LabWireGuard.ps1
[CmdletBinding()]
param([int]$Port = 51820)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\LabCommon.ps1"

$vms = @(Get-LabVMs)
$pub = @{}
foreach ($vm in $vms) {
    $cmd = 'umask 077; mkdir -p /etc/wireguard; ' +
           'test -s /etc/wireguard/wg0.key || wg genkey > /etc/wireguard/wg0.key; ' +
           'wg pubkey < /etc/wireguard/wg0.key'
    $pub[$vm.Name] = (Invoke-LabSsh $vm.Ip $cmd | Select-Object -Last 1).Trim()
    Write-Host "$($vm.Name): $($pub[$vm.Name])"
}

foreach ($vm in $vms) {
    $conf = @(
        '[Interface]'
        "Address = $($vm.WgIp)/24"
        "ListenPort = $Port"
        'PostUp = wg set %i private-key /etc/wireguard/wg0.key'
        ''
    )
    foreach ($peer in $vms | Where-Object { $_.Name -ne $vm.Name }) {
        $conf += "[Peer]  # $($peer.Name) ($($peer.Role))"
        $conf += "PublicKey = $($pub[$peer.Name])"
        $conf += "Endpoint = $($peer.Ip):$Port"
        $conf += "AllowedIPs = $($peer.WgIp)/32"
        $conf += ''
    }
    $text = ($conf -join "`n") + "`n"
    Invoke-LabSsh $vm.Ip 'umask 077; cat > /etc/wireguard/wg0.conf && systemctl enable --quiet wg-quick@wg0 && systemctl restart wg-quick@wg0' -StdIn $text
    Write-Host "$($vm.Name): wg0 aktiv ($($vm.WgIp))"
}

Write-Host '== Verbindungstest'
foreach ($vm in $vms) {
    foreach ($peer in $vms | Where-Object { $_.Name -ne $vm.Name }) {
        Invoke-LabSsh $vm.Ip "ping -c2 -W2 $($peer.WgIp) >/dev/null" | Out-Null
        Write-Host "  $($vm.Name) -> $($peer.Name) ok"
    }
}
Write-Host 'Fertig. Empfohlen: .\Lab.ps1 -Action Save -Snapshot WireGuard'
