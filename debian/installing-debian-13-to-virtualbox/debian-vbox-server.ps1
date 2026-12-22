# Copyright (c) 2026 Dave Prowse | MIT License
# Companion script for Dave's CLI Labs
# Title: Automated Debian server install (VirtualBox on Windows, no GUI)

<#
.SYNOPSIS
    Builds a headless Debian server VM (standard utilities +
    SSH server, no desktop) in VirtualBox, hands-free.

.DESCRIPTION
    Uses VBoxManage's unattended install. VirtualBox's built-in Debian answer
    file (preseed) always installs a desktop, so this script copies it and adds
    one line that picks the "standard" and "SSH server" tasks instead.
    Host port 2222 is forwarded to the VM's SSH port. When it's done:
        ssh -p 2222 labuser@127.0.0.1

.EXAMPLE
    .\debian-vbox-server.ps1
    Downloads the latest Debian netinst ISO (checksum verified) and installs.

.EXAMPLE
    .\debian-vbox-server.ps1 -Iso C:\ISOs\debian-netinst.iso -VmName web01 -SshPort 2223

.NOTES
    Needs VirtualBox 7.x. Installs whatever Debian is current. Works in Windows
    PowerShell 5.1 and PowerShell 7. If Windows blocks the script, run:
        powershell -ExecutionPolicy Bypass -File .\debian-vbox-server.ps1
#>

[CmdletBinding()]
param(
    [string]$Iso,                                  # path to a Debian ISO (optional)
    [string]$VmName   = 'debian-server',
    [string]$User     = 'labuser',
    [string]$FullName = 'Lab User',
    [string]$HostName = '',                        # default: <VmName>.localdomain
    [int]$Cpus        = 1,
    [int]$RamMB       = 1024,
    [int]$DiskMB      = 20480,                     # 20 GB, dynamically allocated
    [string]$TimeZone = 'America/New_York',        # Linux-style time zone name
    [string]$Locale   = 'en_US',
    [int]$SshPort     = 2222,                      # host port -> VM port 22
    [switch]$NoWait,                               # don't wait for SSH to come up
    [string]$IsoDir   = (Join-Path $HOME 'Downloads'),
    [string]$VBoxManage = '',                      # auto-detected if empty
    [string]$TemplateDir = ''                      # auto-detected if empty
)

$ErrorActionPreference = 'Stop'
$DebianMirror = 'https://cdimage.debian.org/debian-cd/current/amd64/iso-cd'
if (-not $HostName) { $HostName = "$VmName.localdomain" }   # must include a domain

# ---- Find VBoxManage.exe (offer to install VirtualBox if it's missing) ------
function Find-VBoxManage {
    $candidates = @()
    if ($env:VBOX_MSI_INSTALL_PATH) { $candidates += Join-Path $env:VBOX_MSI_INSTALL_PATH 'VBoxManage.exe' }
    if ($env:ProgramFiles) { $candidates += Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe' }
    $found = $candidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if (-not $found) {
        $cmd = Get-Command VBoxManage -ErrorAction SilentlyContinue
        if ($cmd) { $found = $cmd.Source }
    }
    return $found
}

# Friendly stop: a plain message instead of a red error block.
function Stop-WithMessage([string]$Message) {
    Write-Host $Message -ForegroundColor Yellow
    exit 1
}

if (-not $VBoxManage) { $VBoxManage = Find-VBoxManage }
if (-not $VBoxManage) {
    $answer = Read-Host "VirtualBox isn't installed. Install it now with winget? (y/N)"
    if ($answer -notmatch '^[Yy]') {
        Stop-WithMessage 'VirtualBox is needed. Get it at https://www.virtualbox.org/wiki/Downloads and run this script again.'
    }
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Stop-WithMessage ("winget not found. Install 'App Installer' from the Microsoft Store " +
               '(https://apps.microsoft.com/detail/9NBLGGH4NNS1), or install VirtualBox from ' +
               'https://www.virtualbox.org/wiki/Downloads, then come back to this script.')
    }
    Write-Host '>> Installing VirtualBox (approve the admin prompt) ...'
    winget install --id Oracle.VirtualBox --exact --accept-source-agreements --accept-package-agreements
    $VBoxManage = Find-VBoxManage
    if (-not $VBoxManage) {
        Stop-WithMessage 'VirtualBox install did not finish. Install it from https://www.virtualbox.org/wiki/Downloads, then run this script again.'
    }
    Write-Host '>> VirtualBox installed.'
}
if (-not $TemplateDir) { $TemplateDir = Join-Path (Split-Path $VBoxManage) 'UnattendedTemplates' }

# ---- Windows hypervisor check ------------------------------------------------
# If Windows' own hypervisor is running (WSL2, Hyper-V, Memory Integrity...),
# VirtualBox runs on top of it in a slower mode (green turtle icon). Just a heads-up.
function Test-HypervisorConflict {
    $present = $false
    try { $present = [bool](Get-CimInstance Win32_ComputerSystem).HypervisorPresent } catch { }
    if (-not $present) { return }

    $causes = @()
    $lxss = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss'
    if (Test-Path $lxss) {
        $wsl2 = Get-ChildItem $lxss -ErrorAction SilentlyContinue |
                Where-Object { (Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue).Version -eq 2 }
        if ($wsl2) {
            $causes += '  - WSL2 (Linux distros installed: ' +
                       (($wsl2 | ForEach-Object { (Get-ItemProperty $_.PSPath).DistributionName }) -join ', ') + ')'
        }
    }
    if (Get-Service vmms -ErrorAction SilentlyContinue) {
        $causes += '  - Hyper-V (Windows feature is installed)'
    }
    $hvci = 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity'
    if ((Get-ItemProperty $hvci -ErrorAction SilentlyContinue).Enabled -eq 1) {
        $causes += '  - Core Isolation > Memory Integrity'
    }
    if (-not $causes) {
        $causes += '  - Virtual Machine Platform, Windows Sandbox or another Windows security feature'
    }

    Write-Host ''
    Write-Host "NOTE: Windows' hypervisor is running, so VirtualBox runs in its slower mode" -ForegroundColor Yellow
    Write-Host '(green turtle icon in the VM window). It still works; the install just takes' -ForegroundColor Yellow
    Write-Host 'longer. Likely cause(s):' -ForegroundColor Yellow
    $causes | ForEach-Object { Write-Host $_ -ForegroundColor Yellow }
    Write-Host ''
}

# Run VBoxManage and stop the script if it fails.
function Invoke-VBox {
    & $VBoxManage @args
    if ($LASTEXITCODE -ne 0) { throw "VBoxManage $($args -join ' ') failed (exit code $LASTEXITCODE)." }
}

# Grab the latest Debian netinst ISO and verify its SHA256 checksum.
function Get-DebianIso {
    $ProgressPreference = 'SilentlyContinue'      # much faster downloads in PS 5.1
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $sums = (Invoke-WebRequest -UseBasicParsing "$DebianMirror/SHA256SUMS").Content
    if ($sums -is [byte[]]) { $sums = [Text.Encoding]::ASCII.GetString($sums) }
    $want = $null; $name = $null
    foreach ($line in ($sums -split "`n")) {
        if ($line -match '^([0-9a-f]{64})\s+(debian-\S+-amd64-netinst\.iso)\s*$') {
            $want = $Matches[1]; $name = $Matches[2]; break
        }
    }
    if (-not $name) { throw 'Could not find a netinst ISO in SHA256SUMS.' }
    New-Item -ItemType Directory -Force -Path $IsoDir | Out-Null
    $path = Join-Path $IsoDir $name
    if (-not (Test-Path $path)) {
        Write-Host ">> Downloading $name to $IsoDir (a few minutes) ..."
        Invoke-WebRequest -UseBasicParsing "$DebianMirror/$name" -OutFile $path
    }
    Write-Host '>> Verifying checksum ...'
    $got = (Get-FileHash $path -Algorithm SHA256).Hash.ToLower()
    if ($got -ne $want) { throw "Checksum mismatch for $path. Delete it and try again." }
    Write-Host '>> Checksum OK.'
    return $path
}

# True when something on 127.0.0.1:$Port answers with an SSH greeting.
function Test-SshBanner([int]$Port) {
    $client = New-Object Net.Sockets.TcpClient
    try {
        $wait = $client.BeginConnect('127.0.0.1', $Port, $null, $null)
        if (-not $wait.AsyncWaitHandle.WaitOne(3000)) { return $false }
        $client.EndConnect($wait)
        $stream = $client.GetStream()
        $stream.ReadTimeout = 5000
        $buf = New-Object byte[] 4
        $n = $stream.Read($buf, 0, 4)
        return ($n -eq 4 -and [Text.Encoding]::ASCII.GetString($buf) -eq 'SSH-')
    } catch {
        return $false
    } finally {
        $client.Close()
    }
}

# ---- Checks -------------------------------------------------------------------
Test-HypervisorConflict
if (-not $Iso) { $Iso = Get-DebianIso }
if (-not (Test-Path $Iso)) { throw "ISO not found: $Iso" }
$Iso = (Resolve-Path $Iso).Path

$existing = & $VBoxManage list vms
if ($existing -match ('^"' + [regex]::Escape($VmName) + '" ')) {
    throw "A VM named '$VmName' already exists. Pick another -VmName or delete it:  VBoxManage unregistervm `"$VmName`" --delete"
}

$stockTemplate = Join-Path $TemplateDir 'debian_preseed.cfg'
if (-not (Test-Path $stockTemplate)) {
    throw "Could not find $stockTemplate. Point -TemplateDir at VirtualBox's UnattendedTemplates folder."
}

# Ask VirtualBox which Debian version is on the ISO, so the VM type always
# matches. Fall back to the generic "Debian (64-bit)" type.
$osType = 'Debian_64'
$known = & $VBoxManage list ostypes
foreach ($line in (& $VBoxManage unattended detect "--iso=$Iso" --machine-readable)) {
    if ($line -match '^OSTypeId="(.+)"$' -and ($known -match ('^ID:\s+' + [regex]::Escape($Matches[1]) + '$'))) {
        $osType = $Matches[1]
    }
}

# Ask for the password (typed twice, hidden, never on the command line).
$password = $env:VM_PASSWORD                      # set this only for testing
if (-not $password) {
    $p1 = Read-Host "Password for user '$User' (also used for root)" -AsSecureString
    $p2 = Read-Host 'Again' -AsSecureString
    $password = (New-Object Net.NetworkCredential('', $p1)).Password
    if ($password -ne (New-Object Net.NetworkCredential('', $p2)).Password) { throw 'Passwords do not match.' }
}
if (-not $password) { throw 'Empty password.' }

$work = Join-Path ([IO.Path]::GetTempPath()) ('debvm-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
try {
    $pwFile = Join-Path $work 'pw.txt'
    [IO.File]::WriteAllText($pwFile, $password)   # UTF-8, no BOM, no newline

    # Server answer file = stock template + "standard + SSH server, no desktop".
    # Written with Linux line endings and no BOM so the Debian installer reads it.
    $out = New-Object Collections.Generic.List[string]
    foreach ($line in [IO.File]::ReadAllLines($stockTemplate)) {
        $out.Add($line)
        if ($line -match 'pkgsel/install-language-support') {
            $out.Add('tasksel tasksel/first multiselect standard, ssh-server')
        }
    }
    if (-not ($out -match '^tasksel tasksel/first')) { throw "Could not add the server task to $stockTemplate (template changed?)." }
    $preseed = Join-Path $work 'debian_server_preseed.cfg'
    [IO.File]::WriteAllText($preseed, (($out -join "`n") + "`n"))

    Write-Host ">> Creating VM '$VmName' ($osType) ..."
    # --default applies VirtualBox's recommended settings for this OS, the same
    # ones the GUI uses (I/O APIC, storage controllers, USB tablet, and so on).
    Invoke-VBox createvm --name $VmName --ostype $osType --default --register
    $cfgFile = $null; $ctlNames = @{}; $sata = $null
    foreach ($line in (& $VBoxManage showvminfo $VmName --machinereadable)) {
        if ($line -match '^CfgFile="(.*)"$') { $cfgFile = $Matches[1] }
        if ($line -match '^storagecontrollername(\d+)="(.*)"$') { $ctlNames[$Matches[1]] = $Matches[2] }
        if ($line -match '^storagecontrollertype(\d+)="IntelAhci"$') { $sata = $Matches[1] }
    }
    $vdi = Join-Path (Split-Path $cfgFile) "$VmName.vdi"

    # NAT networking, with host port $SshPort forwarded to the VM's SSH port.
    Invoke-VBox modifyvm $VmName --cpus $Cpus --memory $RamMB --ioapic on `
        --graphicscontroller vmsvga --vram 16 `
        --nic1 nat --nictype1 82540EM --nat-pf1 "ssh,tcp,127.0.0.1,$SshPort,,22" `
        --boot1 dvd --boot2 disk --boot3 none --boot4 none

    Write-Host ">> Creating $DiskMB MB disk ..."
    Invoke-VBox createmedium disk --filename $vdi --size $DiskMB --format VDI
    # Put the disk on the SATA controller that --default created (or add one).
    if ($null -ne $sata) {
        $ctl = $ctlNames[$sata]
    } else {
        $ctl = 'SATA'
        Invoke-VBox storagectl $VmName --name $ctl --add sata --controller IntelAhci --portcount 4 --bootable on
    }
    Invoke-VBox storageattach $VmName --storagectl $ctl --port 0 --device 0 --type hdd --medium $vdi

    Write-Host '>> Starting unattended install (headless) ...'
    $timer = [Diagnostics.Stopwatch]::StartNew()
    Invoke-VBox unattended install $VmName `
        "--iso=$Iso" `
        "--user=$User" "--password-file=$pwFile" `
        "--full-user-name=$FullName" `
        "--hostname=$HostName" `
        "--locale=$Locale" "--time-zone=$TimeZone" `
        --no-install-additions `
        "--script-template=$preseed" `
        --start-vm=headless
}
finally {
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}

Write-Host '>> Installing in the background. To watch it, run:'
Write-Host "   VBoxManage startvm `"$VmName`" --type separate"

# Wait until the VM's SSH server answers through the port forward.
if (-not $NoWait) {
    Write-Host ">> Waiting for SSH on 127.0.0.1:$SshPort - this can take 10 to 15 minutes or more ..."
    $deadline = (Get-Date).AddMinutes(60)
    while ((Get-Date) -lt $deadline) {
        if (Test-SshBanner $SshPort) {
            Write-Host ''
            Write-Host ('>> Server is up! Install finished in {0}m {1:00}s.' -f `
                [int][math]::Floor($timer.Elapsed.TotalMinutes), $timer.Elapsed.Seconds) -ForegroundColor Green
            break
        }
        Write-Host '.' -NoNewline
        Start-Sleep -Seconds 10
    }
}

Write-Host ''
Write-Host ">> Log in with:  ssh -p $SshPort $User@127.0.0.1"
Write-Host "   User: $User (member of sudo)   Hostname: $HostName"
Write-Host "   Stop the server:  VBoxManage controlvm `"$VmName`" acpipowerbutton"
Write-Host "   Start it again:   VBoxManage startvm `"$VmName`" --type headless"
