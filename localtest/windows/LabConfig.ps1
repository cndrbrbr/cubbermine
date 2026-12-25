# LabConfig.ps1 - Einstellungen fuer das lokale Cubbermine-Labor (siehe localtest.md)
# Wird von allen Lab-Skripten per ". $PSScriptRoot\LabConfig.ps1" geladen.
# Pfade und Adressen hier anpassen, nicht in den einzelnen Skripten.

$Lab = @{
    # Ablageort der VMs auf dem Windows-Rechner (schnelle SSD/NVMe)
    VmRoot      = 'C:\VMs\cubbermine'

    # Vorlage (von Hand installiert, siehe localtest.md 3.2), muss ausgeschaltet sein
    Template    = 'C:\VMs\cubbermine\cm-vorlage\cm-vorlage.vmx'
    TemplateIp  = '192.168.50.9'

    # VMware-NAT-Netz VMnet8, im Virtual Network Editor auf 192.168.50.0/24 umgestellt
    HostIp      = '192.168.50.1'     # Adresse des Windows-Rechners im VMnet8
    Gateway     = '192.168.50.2'     # NAT-Gateway von VMware
    Prefix      = 24

    # K3s-Version fest vorgeben (gleiche Version auf allen Nodes), z. B. 'v1.34.2+k3s1'
    K3sVersion  = ''

    # restic-Ziel als Stellvertreter der Storage Box
    ResticPath  = 'D:\cubbermine-restic'
    ResticPort  = 8000

    # Die VMs. cm0 nur fuer Variante B mit eigener Control Plane (Enabled = $true setzen).
    VMs = @(
        @{ Name = 'cm0'; Enabled = $false; Cpu = 2; MemMB = 4096; DataGB = 0;  Ip = '192.168.50.10'; WgIp = '10.10.0.10'; Role = 'Steuerung' }
        @{ Name = 'cm1'; Enabled = $true;  Cpu = 4; MemMB = 8192; DataGB = 40; Ip = '192.168.50.11'; WgIp = '10.10.0.11'; Role = 'MeckMinecraft' }
        @{ Name = 'cm2'; Enabled = $true;  Cpu = 4; MemMB = 8192; DataGB = 60; Ip = '192.168.50.12'; WgIp = '10.10.0.12'; Role = 'NC3' }
        @{ Name = 'cm3'; Enabled = $true;  Cpu = 2; MemMB = 4096; DataGB = 20; Ip = '192.168.50.13'; WgIp = '10.10.0.13'; Role = 'Codefield' }
    )
}
