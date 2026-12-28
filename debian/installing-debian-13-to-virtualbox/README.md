# ⚙️ Installing Debian into VirtualBox

<!-- --8<-- [start:tested] -->
> **Last tested:** December 2026 (Debian 13.8, VirtualBox 7.2.22, Windows 11).
<!-- --8<-- [end:tested] -->

In this lab we install Debian GNU/Linux into a VirtualBox virtual machine on a Windows host using the automated (unattended) installer. YES!!

This is a fast, easy, and free way to get a Linux virtual machine running so that you can learn and test Linux properly in a complete environment.

📺 Watch the video: [Installing Debian 13 into VirtualBox](https://youtu.be/wafQDI5nLdg)

🌐 Website: https://davescli.com/Debian/installing-debian-into-virtualbox/#lab

> **Note:** In the video I use an x64-based processor and the amd64 netinst ISO version of Debian. Versions will be newer when you read this. Use the current ones.

> **Note:** Want to install in the terminal via script instead of in the GUI? The `debian-vbox-desktop` and `debian-vbox-server` scripts in this folder (`.ps1` for Windows PowerShell, `.sh` for macOS) build the VM hands-free with VirtualBox's unattended install, in about 5 to 15 minutes. For more information about the scripts, see [Appendix E](#appendix-e-install-debian-with-the-scripts-terminal). *Awesome fun!*

---

🎓 [Check out my video courses!!](https://oreillymedia.pxf.io/oreilly-search-labs)

---

## Prerequisites

- A Windows 11 system with an x64-based processor
  - Hardware virtualization (Intel VT-x or AMD-V) enabled in UEFI/BIOS
  - 8 GB Host RAM or more recommended (2 GB goes to the VM)
  - 20 GB of free disk space or more
- Administrator access to Windows
- An Internet connection (the netinst ISO downloads packages during the install)

> **Note:** You can install VirtualBox to macOS, Linux, and Solaris as well!

---

## Step 1 — Download and Install VirtualBox

1. Open [https://www.virtualbox.org/wiki/Downloads](https://www.virtualbox.org/wiki/Downloads).
2. Click **Windows hosts** and save the installer.

Verify the download. Compare the hash of the file with the entry for it in the official `SHA256SUMS` file: `https://download.virtualbox.org/virtualbox/7.2.22/SHA256SUMS` (replace `7.2.22` with the version you downloaded).

```powershell
cd ~\Downloads
Get-FileHash .\VirtualBox-*-Win.exe -Algorithm SHA256
```

Expected: the hash matches the one listed for that file in `SHA256SUMS`.

Run the installer as an administrator and accept the defaults. The installer adds a VirtualBox group to the Start menu.

> Note: The VirtualBox Extension Pack is not needed for this lab and is not installed.

> Note: If the VM runs slowly later (a green turtle icon appears in the lower-right corner of the VM window), see [Appendix D — Windows 11 and Hyper-V](#appendix-d--windows-11-and-hyper-v).

---

## Step 2 — Download the Debian 13 ISO

### Identify the hardware platform

The ISO must match the processor architecture of the Windows system.

**Method 1 — System Information**

1. Press **Win + R**, type `msinfo32`, press **Enter**.
2. Click **System Summary**.
3. Locate **System Type**.

Expected: `x64-based PC` (this lab) or `ARM64-based PC`.

**Method 2 — Command Prompt or PowerShell: systeminfo**

```powershell
systeminfo | findstr /C:"System Type"
```

**Method 3 — PowerShell: Get-ComputerInfo**

```powershell
Get-ComputerInfo -Property "CsSystemType","OsArchitecture"
```

Expected: `x64-based PC` and `64-bit`.

> **Sidebar — ARM64 Windows**
>
> VirtualBox 7.2 includes experimental support for Windows 11 on Arm64 hosts. x86_64 VMs do not run on an Arm64 host, so the amd64 ISO is not an option there. VirtualBox does not offer unattended installation on Arm hosts, so the automated install in this lab does not apply there. The Debian arm64 ISO is not covered or tested in this lab.

### Download the ISO

Get the ISO from the Debian website.

1. Open [https://www.debian.org/download](https://www.debian.org/download).
2. Download the Debian 13 **netinst** image for 64-bit PC (amd64). The filename follows this pattern: `debian-13.x.0-amd64-netinst.iso`.

Verify the download against the official checksum file: `https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/SHA512SUMS`

```powershell
cd ~\Downloads
Get-FileHash .\debian-13.*-amd64-netinst.iso -Algorithm SHA512
```

Expected: the hash matches the entry for your ISO in `SHA512SUMS`.

> Note: If the hash is truncated, try one of the following commands to display it in its entirety:
> ```
> Get-FileHash .\debian-13.*-amd64-netinst.iso -Algorithm SHA512 | Format-List
> ```
> ```
> (Get-FileHash .\debian-13.*-amd64-netinst.iso -Algorithm SHA512).Hash
> ```

> Note: Debian also provides a signature file (`SHA512SUMS.sign`) and a verification guide at [https://www.debian.org/CD/verify](https://www.debian.org/CD/verify).

> Note: Do not use the live ISO. It is not suitable for the unattended install in VirtualBox. (However, it's a great way to test drive Debian from USB!)

> Note: If you need an ISO for a different hardware platform (e.g. arm64) then go to https://www.debian.org/distrib/. However, you won't be able to do an automated installation with any ISO except AMD64.

---

## Step 3 — Create the Virtual Machine

Open **VirtualBox**. In VirtualBox Manager, click **Home**, then click **New**.

**Name and Operating System**

|Field|Value|
|---|---|
|Name|`debian13`|
|ISO Image|The Debian 13 netinst ISO you downloaded|
|Type|Linux|
|Subtype|Debian|
|Version|Debian 13 Trixie (64-bit)|
|Install Guest Additions|Checked|

> Note: If Guest Additions are not installed properly (as they may fail during automated installations), see [Appendix A — Install VirtualBox Guest Additions](#appendix-a--install-virtualbox-guest-additions) for a step-by-step procedure. 

Leave **Skip Unattended Installation** unchecked. VirtualBox detects the ISO and enables the unattended install.

**Unattended Guest OS Install**

|Field|Value|
|---|---|
|Username|Your choice (lowercase)|
|Password|A strong, unique password. Do not reuse a password from another system.|
|Hostname|`debian13` (or your choice)|
|Domain name|`local` (or your choice)|

**Hardware**

|Field|Value|
|---|---|
|Base Memory|2048 MB|
|Processors|1|
|Use EFI|Checked|

**Virtual Hard Disk**

- Select **Create a Virtual Hard Disk Now**.
- Disk size: 20 GB.

Click **Finish**. The installation runs automatically (5-15 minutes) and the VM reboots when it is finished. Do not press anything during the install.

> Note: Leave the VM network adapter at its default, **NAT**. Nothing on the network can initiate a connection to the VM. If you want to have multiple VMs communicate with each other, then select **NAT NETWORK** for each of them. 

---

## Step 4 — Run the VM and Basic Usage

### Run the VM

Select the VM and click **Start** or simply double-click it. That will boot it up.

> Note: To capture the keyboard and/or go full-screen, see [Appendix B — Host Key and Screen Size](#appendix-b--host-key-and-screen-size)

Log in with the username and password you created.

### Basic usage

Open a terminal (**Activities** → search for **Terminal**).

Confirm the OS version:

```bash
cat /etc/os-release
```

Expected: `PRETTY_NAME="Debian GNU/Linux 13 (trixie)"`.

Show the kernel version, hostname, and IP address:

```bash
uname -r
hostnamectl
ip -br address
```

Verify administrative access:

```bash
sudo whoami
```

Expected: `root`.

> Note: A typical `whoami` command noramlly returns your username (for example, dave) but when you run it with `sudo` the system sees you as the root user - the administrator of Linux. 

---
> **Sidebar — Save and restore the machine state**
>
> Leave the terminal open. Then save the state of the VM:
>
> 1. In the VM window, do one of the following:
>    - Click **File** → **Close**
>    - Click the X in the upper-right corner.
> 2. Select the **Save the machine state** radio button and click **OK**.
> 3. The VM window closes and the VM shows **Saved** in VirtualBox Manager.
>
> Restore the VM:
>
> 1. In VirtualBox Manager, select the VM and click **Start**.
>
> Expected: the VM resumes exactly where you left off, with the terminal still open. There is no boot process.

---

> **Sidebar — Updating the system is a good general practice for Debian clients.**
> 
> `sudo apt update && sudo apt upgrade -y`
> 
> *However*: This is not usually a good idea for proper Debian servers. The `-y` option approves the upgrade automatically without review. On servers, review the pending updates first and test them before applying.
---

Check memory and disk:

```bash
free -h
df -h /
```

Create and read a test file:

1. Move to the Documents directory:

   ```bash
   cd Documents
   ```

2. Create the file:

   ```bash
   echo "This is a test!!!" > test.txt
   ```

3. Display the contents of the file:

   ```bash
   cat test.txt
   ```

Expected: `This is a test!!!` 

> **Note:** A single `>` will overwrite the file. To *append* the file use a double `>>`. 

---
> *Fun Commands* — Install `cowsay` and `fortune` and use them together to have Tux say something random:
> 
> ```
> sudo apt install cowsay fortune
> fortune | cowsay -f tux
> ```
---

Finally, shut down the VM:

```bash
sudo systemctl poweroff
```

> Note: Or `sudo poweroff`. There are many ways to shutdown Debian!

## 🏁 THAT'S THE END OF THE LAB! GREAT WORK!

---

## Thanks

A big thank you to the Debian Project and its volunteers, and to the VirtualBox team, for making great free and open-source tools that let all of us learn Linux. 🙏


---

## Links

- VirtualBox downloads (https://www.virtualbox.org/wiki/Downloads)
- VirtualBox User Guide (https://docs.oracle.com/en/virtualization/virtualbox/7.2/user/)
- Debian download (https://www.debian.org/download)
- Debian ISO verification (https://www.debian.org/CD/verify)
- Debian 13 Installation Guide (https://www.debian.org/releases/trixie/installmanual.en.html)
- msinfo32 (https://learn.microsoft.com/windows-server/administration/windows-commands/msinfo32)
- systeminfo (https://learn.microsoft.com/windows-server/administration/windows-commands/systeminfo)
- Get-ComputerInfo (https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/get-computerinfo)

---

## Notes

- VirtualBox scans the ISO and prepares the install automatically. You can run the same process from the command line with `VBoxManage unattended`.
- The Guest Additions option installs drivers that improve display, clipboard, and mouse integration.
- Take a snapshot of the VM after a clean install (**Machine** → **Take Snapshot**) so you can roll back after experiments.

---

## Appendix A — Install VirtualBox Guest Additions

The VirtualBox Guest Additions for the Debian virtual machine may not load correctly. This is common if you are doing an automated installation of Debian. To remedy the situation do the following:

1. Complete the Debian installation and reboot the VM.
2. Install tools and kernel headers
```console
sudo apt update
sudo apt install build-essential dkms linux-headers-$(uname -r)
```
3. Mount the Guest Additions ISO (In the VirtualBox VM) by going to the menu bar and clicking **Devices > Insert Guest Additions CD Image**
4. Run the installer script from the mounted drive
```console
sudo mount /dev/cdrom /mnt
sudo bash /mnt/VBoxLinuxAdditions.run
```
5. Reboot the VM.

Now you should have additional screen resizing options, shared clipboard, and drag-and-drop functionality. 

---

## Appendix B — Host Key and Screen Size

### Capture and release the keyboard

Click inside the VM window to capture the mouse and keyboard. To release them back to Windows, press the **Host key**.

- The default Host key is **Right Ctrl**.
- The current Host key is displayed in the status bar at the bottom of the VM window.
- To change it, go to **File** → **Preferences** → **Input**.

### Maximize the screen

Guest Additions must be installed. See Appendix A if they are not.

- **Auto-resize:** Click **View** → **Auto-resize Guest Display**. Then maximize the VM window as you would any Windows window, and the Debian desktop resizes to match.
- **Full screen:** Click **View** → **Full-screen Mode**, or press **Host + F**. Press **Host + F** again to exit.

### Host key combinations

"Host" means the Host key (Right Ctrl by default).

|Keys|Action|
|---|---|
|Host + F|Toggle full-screen mode|
|Host + A|Resize the VM window to the guest's current resolution|
|Host + C|Toggle scaled mode|
|Host + Del|Send Ctrl+Alt+Del to the guest|
|Host + F1 to F12|Send Ctrl+Alt+F1 to F12 to the guest (switches virtual terminals in a Linux guest)|
|Host + Backspace|Send Ctrl+Alt+Backspace to the guest|

> Note: See the VirtualBox documentation for more: https://docs.oracle.com/en/virtualization/virtualbox/7.2/user/working-with-vms.html#ct_working-with-vms

---

## Appendix C — Full Uninstall / Revert

Follow these steps to return the Windows system to its original state.

### Remove the VM

1. Shut down the VM.
2. In VirtualBox Manager, right-click the VM and select **Remove**.
3. Select **Delete all files**.

### Uninstall VirtualBox

1. Open **Settings** → **Apps** → **Installed apps**.
2. Select **Oracle VirtualBox** → **Uninstall**.

### Remove the downloaded files

```powershell
Remove-Item ~\Downloads\debian-13.*-amd64-netinst.iso
Remove-Item ~\Downloads\VirtualBox-*-Win.exe
```

### Restore Hyper-V features (only if you disabled them in Appendix D)

1. Press **Win + R**, type `optionalfeatures`, press **Enter**.
2. Select the features you cleared (**Hyper-V**, **Virtual Machine Platform**, **Windows Hypervisor Platform**).
3. Click **OK** and restart Windows.

---

## Appendix D — Windows 11 and Hyper-V

If Hyper-V, Virtual Machine Platform, or Windows Hypervisor Platform are enabled on the host, VirtualBox may run VMs in a slower mode. A green turtle icon in the lower-right corner of a running VM window indicates this.

> ⚠️ **WARNING** ⚠️ WSL2 and some Windows security features depend on these components. Only disable them if you are certain you do not need them.

To disable these features:

1. Press **Win + R**, type `optionalfeatures`, press **Enter**.
2. Clear **Hyper-V**, **Virtual Machine Platform**, and **Windows Hypervisor Platform**.
3. Click **OK** and restart Windows.

---

## Appendix E: Install Debian with the Scripts (Terminal)

The scripts in this lab's folder do the whole install for you: download the latest Debian netinst ISO (and verify its checksum), create the VM, and run the unattended install. You just type a password and wait.

| Script | Host | What you get |
|---|---|---|
| `debian-vbox-desktop.ps1` | Windows | Debian with the GNOME desktop, in a VM window |
| `debian-vbox-server.ps1` | Windows | Debian server (no desktop), reachable over SSH |
| `debian-vbox-desktop.sh` | macOS | Debian with the GNOME desktop, in a VM window |
| `debian-vbox-server.sh` | macOS | Debian server (no desktop), reachable over SSH |

Defaults: user `labuser`, desktop = 2 GB RAM / 25 GB disk, server = 1 GB RAM / 20 GB disk (disks only use the space they need). Windows uses 1 CPU, macOS uses 2.

> **Note:** If VirtualBox isn't installed yet, the scripts offer to install it for you (with `winget` on Windows, Homebrew on macOS).

### Windows (PowerShell)

1. Download the script you want from this lab's folder into your **Downloads** folder.

2. Open **PowerShell** as a regular user (not as Administrator), and go to Downloads:

    ```powershell
    cd $HOME\Downloads
    ```

3. Run the script.

    Desktop:

    ```powershell
    .\debian-vbox-desktop.ps1
    ```

    Server:

    ```powershell
    .\debian-vbox-server.ps1
    ```

    > **Note:** If you get "running scripts is disabled on this system" or "is not digitally signed", Windows' execution policy is blocking it. Run it this way instead (this one run only, no system change): `powershell -ExecutionPolicy Bypass -File .\debian-vbox-desktop.ps1`

4. Type a password for `labuser` (twice). It's also used for `root`.

5. Wait. The script shows dots while it works, then the total time, for example: `Install finished in 9m 41s.`

6. Server only: log in from PowerShell:

    ```powershell
    ssh -p 2222 labuser@127.0.0.1
    ```

**Options** (add to the end of the command):

```powershell
.\debian-vbox-desktop.ps1 -VmName my-debian -User dave -Cpus 2 -RamMB 4096
```

Other options: `-DiskMB`, `-TimeZone`, `-Iso C:\path\to\your.iso` (use an ISO you already have), `-SshPort` (server). See them all with:

```powershell
Get-Help .\debian-vbox-server.ps1 -Detailed
```

### macOS (Terminal)

Works on Apple Silicon and Intel Macs.

1. Download the script you want from this lab's folder into your **Downloads** folder.

2. Open **Terminal**, go to Downloads, and make the scripts executable:

    ```bash
    cd ~/Downloads
    chmod +x debian-vbox-*.sh
    ```

3. Run the script.

    Desktop:

    ```bash
    ./debian-vbox-desktop.sh
    ```

    Server:

    ```bash
    ./debian-vbox-server.sh
    ```

4. Type a password for `labuser` (twice). It's also used for `root`.

5. Wait for `Install finished in ...`.

6. Server only: log in:

    ```bash
    ssh -p 2222 labuser@127.0.0.1
    ```

**Options** (set before the command):

```bash
VM_NAME=my-debian VM_USER=dave VM_RAM=4096 ./debian-vbox-desktop.sh
```

Other options: `VM_CPUS`, `VM_DISK`, `VM_TZ`, `SSH_PORT` (server). To use an ISO you already have, add its path: `./debian-vbox-server.sh ~/Downloads/debian.iso`

### Managing the server VM

```bash
VBoxManage startvm debian-server --type headless     # start it (no window)
VBoxManage controlvm debian-server acpipowerbutton   # shut it down
VBoxManage startvm debian-server --type separate     # watch its screen
```

### Troubleshooting

- **"A VM named ... already exists"**: pick another name, or delete the old VM:

    ```bash
    VBoxManage unregistervm debian-desktop --delete
    ```

- **Very slow, or a green turtle icon in the VM window (Windows)**: Windows' own hypervisor is on (WSL2, Hyper-V, or Memory Integrity). VirtualBox still works, just slower. The script tells you which one it found. Stick with 1 CPU.

- **SSH says "REMOTE HOST IDENTIFICATION HAS CHANGED"** after rebuilding the server: clear the old key, then connect again:

    ```bash
    ssh-keygen -R "[127.0.0.1]:2222"
    ```

- **Port 2222 is already in use**: run the server script with `-SshPort 2223` (Windows) or `SSH_PORT=2223` (macOS), then `ssh -p 2223 labuser@127.0.0.1`.

- **Guest Additions** are not installed by the scripts (they don't install properly during the automated install). See Appendix A.