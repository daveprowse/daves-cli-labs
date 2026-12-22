#!/bin/bash
# Copyright (c) 2026 Dave Prowse | MIT License
# Companion script for Dave's CLI Labs
# Title: Automated Debian desktop install (VirtualBox on macOS)
#
# Builds a Debian VM with the GNOME desktop, hands-free,
# using VBoxManage's unattended install (the same engine as the GUI's
# unattended install, just from the command line).
# Guest Additions are NOT installed: they don't install properly during the
# automated install. See Appendix A in the lab doc to add them afterward.
# Works on Apple Silicon (arm64 Debian) and Intel Macs (amd64 Debian).
#
# Usage:  ./debian-vbox-desktop.sh [path/to/debian-netinst.iso]
#         No ISO given? The script downloads the latest netinst and checks it.
#
# Override any setting below from the command line, for example:
#         VM_NAME=deb-test VM_RAM=8192 ./debian-vbox-desktop.sh
# Set VM_PASSWORD to skip the password prompt (handy for testing only).
#
# Needs: VirtualBox 7.1+ on Apple Silicon, 7.x on Intel. Installs whatever Debian is current.

set -euo pipefail

# ---- Settings ---------------------------------------------------------------
VM_NAME="${VM_NAME:-debian-desktop}"
VM_USER="${VM_USER:-labuser}"
VM_FULLNAME="${VM_FULLNAME:-Lab User}"
VM_HOSTNAME="${VM_HOSTNAME:-${VM_NAME}.localdomain}"   # must include a domain
VM_CPUS="${VM_CPUS:-2}"
VM_RAM="${VM_RAM:-2048}"            # MB
VM_DISK="${VM_DISK:-25600}"         # MB (25 GB, dynamically allocated)
VM_TZ="${VM_TZ:-America/New_York}"
VM_LOCALE="${VM_LOCALE:-en_US}"
WAIT_FOR_INSTALL="${WAIT_FOR_INSTALL:-yes}" # wait for the install to finish
ISO_DIR="${ISO_DIR:-$HOME/Downloads}"
# Folder holding VirtualBox's UnattendedTemplates (auto-detected if empty)
VBOX_TEMPLATES="${VBOX_TEMPLATES:-}"
# ----------------------------------------------------------------------------

die() { echo "ERROR: $*" >&2; exit 1; }

# Plain stop message (no "ERROR:" prefix) for friendly exits.
stop() { echo "$*"; exit 1; }

# ---- VirtualBox: offer to install it with Homebrew if it's missing ----------
PATH="$PATH:/usr/local/bin:/Applications/VirtualBox.app/Contents/MacOS"
if ! command -v VBoxManage >/dev/null 2>&1; then
    read -r -p "VirtualBox isn't installed. Install it now with Homebrew? (y/N) " answer
    [[ "$answer" =~ ^[Yy] ]] \
        || stop "VirtualBox is needed. Get it at https://www.virtualbox.org/wiki/Downloads and run this script again."
    BREW="$(command -v brew || true)"
    for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
        if [[ -z "$BREW" && -x "$b" ]]; then BREW="$b"; fi
    done
    [[ -n "$BREW" ]] \
        || stop "Homebrew not found. Install it from https://brew.sh, then come back to this script."
    echo ">> Installing VirtualBox (macOS will ask for your password) ..."
    "$BREW" install --cask virtualbox || die "Homebrew could not install VirtualBox."
    hash -r
    command -v VBoxManage >/dev/null 2>&1 \
        || stop "VirtualBox installed, but VBoxManage isn't found yet. Open a new Terminal and run this script again."
    if [[ "$(uname -m)" == "x86_64" ]]; then
        stop ">> VirtualBox installed. On Intel Macs, allow Oracle's software in
   System Settings > Privacy & Security (restart if asked), then run this script again."
    fi
    echo ">> VirtualBox installed."
fi

# Apple Silicon runs arm64 guests; Intel Macs run amd64 guests.
case "$(uname -m)" in
    arm64)  ARCH="arm64"; OSTYPE="Debian_arm64" ;;
    x86_64) ARCH="amd64"; OSTYPE="Debian_64" ;;
    *)      die "Unsupported CPU: $(uname -m)" ;;
esac
DEBIAN_MIRROR="https://cdimage.debian.org/debian-cd/current/${ARCH}/iso-cd"

# Grab the latest Debian netinst ISO and verify its SHA256 checksum.
download_iso() {
    mkdir -p "$ISO_DIR"
    local sums name want got
    sums="$(curl -fsSL "$DEBIAN_MIRROR/SHA256SUMS")" || die "Could not reach $DEBIAN_MIRROR"
    name="$(echo "$sums" | awk -v a="$ARCH" '$2 ~ ("-" a "-netinst\\.iso$") {print $2; exit}')"
    [[ -n "$name" ]] || die "Could not find a netinst ISO in SHA256SUMS."
    ISO="$ISO_DIR/$name"
    if [[ ! -f "$ISO" ]]; then
        echo ">> Downloading $name to $ISO_DIR ..."
        curl -fL --progress-bar -o "$ISO" "$DEBIAN_MIRROR/$name"
    fi
    echo ">> Verifying checksum ..."
    want="$(echo "$sums" | awk -v n="$name" '$2 == n {print $1}')"
    got="$(shasum -a 256 "$ISO" | awk '{print $1}')"
    [[ "$want" == "$got" ]] || die "Checksum mismatch for $ISO. Delete it and try again."
    echo ">> Checksum OK."
}

# Find VirtualBox's stock Debian preseed template.
find_template() {
    local d
    for d in "$VBOX_TEMPLATES" \
             /Applications/VirtualBox.app/Contents/MacOS/UnattendedTemplates \
             /Applications/VirtualBox.app/Contents/Resources/UnattendedTemplates; do
        if [[ -n "$d" && -f "$d/debian_preseed.cfg" ]]; then
            echo "$d/debian_preseed.cfg"
            return 0
        fi
    done
    return 1
}

ISO="${1:-}"
if [[ -z "$ISO" ]]; then
    download_iso
fi
[[ -f "$ISO" ]] || die "ISO not found: $ISO"

if VBoxManage showvminfo "$VM_NAME" >/dev/null 2>&1; then
    die "A VM named '$VM_NAME' already exists. Pick another VM_NAME or delete it:
       VBoxManage unregistervm \"$VM_NAME\" --delete"
fi

# Ask VirtualBox which Debian version is on the ISO, so the VM type always
# matches. Fall back to the generic Debian type for this CPU.
DETECTED="$(VBoxManage unattended detect --iso="$ISO" --machine-readable 2>/dev/null \
            | sed -n 's/^OSTypeId="\(.*\)"$/\1/p' || true)"
if [[ -n "$DETECTED" ]] && grep -q "^ID: *${DETECTED}$" <<< "$(VBoxManage list ostypes)"; then
    OSTYPE="$DETECTED"
fi

# Ask for the password (typed twice, never shown, never on the command line).
if [[ -z "${VM_PASSWORD:-}" ]]; then
    read -r -s -p "Password for user '$VM_USER' (also used for root): " VM_PASSWORD; echo
    read -r -s -p "Again: " PW2; echo
    [[ "$VM_PASSWORD" == "$PW2" ]] || die "Passwords do not match."
fi
[[ -n "$VM_PASSWORD" ]] || die "Empty password."

WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT
PWFILE="$WORKDIR/pw"
( umask 077; printf '%s' "$VM_PASSWORD" > "$PWFILE" )

# The stock answer file names amd64 kernel/header packages. On Apple
# Silicon, use a copy with arm64 swapped in. Intel Macs use it as is.
TEMPLATE_OPT=()
if [[ "$ARCH" == "arm64" ]]; then
    STOCK_TEMPLATE="$(find_template)" || die "Could not find VirtualBox's debian_preseed.cfg.
       Set VBOX_TEMPLATES to the folder that holds it."
    PRESEED="$WORKDIR/debian_arm64_preseed.cfg"
    sed 's/-amd64/-arm64/g' "$STOCK_TEMPLATE" > "$PRESEED"
    TEMPLATE_OPT=(--script-template="$PRESEED")
fi

echo ">> Creating VM '$VM_NAME' ($OSTYPE) ..."
# --default applies VirtualBox's recommended settings for this OS, the same
# ones the GUI uses (I/O APIC, storage controllers, USB tablet, and so on).
if [[ "$ARCH" == "arm64" ]]; then
    VBoxManage createvm --name "$VM_NAME" --ostype "$OSTYPE" --platform-architecture=arm --default --register
else
    VBoxManage createvm --name "$VM_NAME" --ostype "$OSTYPE" --default --register
fi
VMINFO="$(VBoxManage showvminfo "$VM_NAME" --machinereadable)"
VM_DIR="$(dirname "$(awk -F'"' '/^CfgFile=/ {print $2}' <<< "$VMINFO")")"

VBoxManage modifyvm "$VM_NAME" \
    --cpus "$VM_CPUS" --memory "$VM_RAM" \
    --graphicscontroller vmsvga --vram 128 \
    --nic1 nat --nictype1 82540EM \
    --clipboard-mode bidirectional --drag-and-drop bidirectional \
    --boot1 dvd --boot2 disk --boot3 none --boot4 none

echo ">> Creating ${VM_DISK} MB disk ..."
VBoxManage createmedium disk --filename "$VM_DIR/$VM_NAME.vdi" \
    --size "$VM_DISK" --format VDI
# Put the disk on the controller that --default created: SATA on Intel Macs,
# VirtIO SCSI on Apple Silicon. Add one if it's missing.
if [[ "$ARCH" == "arm64" ]]; then
    WANT_TYPE="VirtioSCSI"
else
    WANT_TYPE="IntelAhci"
fi
CTL_NUM="$(sed -n "s/^storagecontrollertype\([0-9]*\)=\"${WANT_TYPE}\"$/\1/p" <<< "$VMINFO" | head -n 1)"
if [[ -n "$CTL_NUM" ]]; then
    CTL="$(sed -n "s/^storagecontrollername${CTL_NUM}=\"\(.*\)\"$/\1/p" <<< "$VMINFO")"
elif [[ "$ARCH" == "arm64" ]]; then
    CTL="VirtIO"
    VBoxManage storagectl "$VM_NAME" --name "$CTL" --add virtio \
        --controller VirtIO --portcount 4 --bootable on
else
    CTL="SATA"
    VBoxManage storagectl "$VM_NAME" --name "$CTL" --add sata \
        --controller IntelAhci --portcount 4 --bootable on
fi
VBoxManage storageattach "$VM_NAME" --storagectl "$CTL" \
    --port 0 --device 0 --type hdd --medium "$VM_DIR/$VM_NAME.vdi"

# Debian's default answers install GNOME + standard utilities.
echo ">> Starting unattended install ..."
SECONDS=0   # bash's built-in timer
VBoxManage unattended install "$VM_NAME" \
    --iso="$ISO" \
    --user="$VM_USER" --password-file="$PWFILE" \
    --full-user-name="$VM_FULLNAME" \
    --hostname="$VM_HOSTNAME" \
    --locale="$VM_LOCALE" --time-zone="$VM_TZ" \
    --no-install-additions \
    ${TEMPLATE_OPT[@]+"${TEMPLATE_OPT[@]}"} \
    --start-vm=gui

echo
echo ">> The VM window is open and Debian is installing itself."
echo "   With the netinst ISO, GNOME is downloaded during the install."

# Wait for the installer's final reboot: VirtualBox logs a VM reset in VBox.log.
if [[ "$WAIT_FOR_INSTALL" == "yes" ]]; then
    echo ">> Waiting for the install to finish - this can take 10 to 15 minutes or more ..."
    echo "   (Ctrl+C stops the waiting, not the install.)"
    finished="no"
    for (( i = 0; i < 540; i++ )); do        # up to 90 minutes
        sleep 10
        if grep -q "to 'RESETTING'" "$VM_DIR/Logs/VBox.log" 2>/dev/null; then
            finished="yes"
            break
        fi
        printf '.'
    done
    echo
    if [[ "$finished" == "yes" ]]; then
        printf '>> Install finished in %dm %02ds. The VM is rebooting to the login screen.\n' \
            $((SECONDS / 60)) $((SECONDS % 60))
    else
        echo ">> Stopped waiting after 90 minutes. Check the VM window."
    fi
fi

cat <<MSG

   User: $VM_USER  (member of sudo)   Hostname: $VM_HOSTNAME
   Tip: once it's installed, remove the install ISOs in Settings > Storage.

>> Note: Guest Additions are not part of this install (they don't install
   properly during the automated install). See Appendix A in the lab doc.
MSG
