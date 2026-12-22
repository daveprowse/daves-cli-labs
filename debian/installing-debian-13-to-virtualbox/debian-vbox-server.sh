#!/bin/bash
# Copyright (c) 2026 Dave Prowse | MIT License
# Companion script for Dave's CLI Labs
# Title: Automated Debian server install (VirtualBox on macOS, no GUI)
#
# Builds a headless Debian server VM (standard utilities +
# SSH server, no desktop), hands-free, with VBoxManage unattended install.
# Works on Apple Silicon (arm64 Debian) and Intel Macs (amd64 Debian).
#
# VirtualBox's built-in Debian answer file (preseed) always installs a
# desktop, so this script copies it and adds one line that picks the
# "standard" and "SSH server" tasks instead. VirtualBox does the rest.
#
# Usage:  ./debian-vbox-server.sh [path/to/debian-netinst.iso]
#         No ISO given? The script downloads the latest netinst and checks it.
#
# When it finishes, log in from your Mac with:
#         ssh -p 2222 labuser@127.0.0.1
#
# Override any setting below from the command line, for example:
#         VM_NAME=web01 SSH_PORT=2223 ./debian-vbox-server.sh
# Set VM_PASSWORD to skip the password prompt (handy for testing only).
#
# Needs: VirtualBox 7.1+ on Apple Silicon, 7.x on Intel. Installs whatever Debian is current.

set -euo pipefail

# ---- Settings ---------------------------------------------------------------
VM_NAME="${VM_NAME:-debian-server}"
VM_USER="${VM_USER:-labuser}"
VM_FULLNAME="${VM_FULLNAME:-Lab User}"
VM_HOSTNAME="${VM_HOSTNAME:-${VM_NAME}.localdomain}"   # must include a domain
VM_CPUS="${VM_CPUS:-2}"
VM_RAM="${VM_RAM:-1024}"            # MB
VM_DISK="${VM_DISK:-20480}"         # MB (20 GB, dynamically allocated)
VM_TZ="${VM_TZ:-America/New_York}"
VM_LOCALE="${VM_LOCALE:-en_US}"
SSH_PORT="${SSH_PORT:-2222}"        # Mac port forwarded to the VM's port 22
WAIT_FOR_SSH="${WAIT_FOR_SSH:-yes}" # wait until the server answers on SSH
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

# True when something on 127.0.0.1:$SSH_PORT answers with an SSH greeting.
ssh_is_up() {
    local banner
    banner="$(bash -c "exec 3<>/dev/tcp/127.0.0.1/${SSH_PORT} && read -r -t 5 line <&3 && echo \"\$line\"" 2>/dev/null || true)"
    [[ "$banner" == SSH-* ]]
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

STOCK_TEMPLATE="$(find_template)" || die "Could not find VirtualBox's debian_preseed.cfg.
       Set VBOX_TEMPLATES to the folder that holds it."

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

# Server answer file = stock template + "standard + SSH server, no desktop".
# The stock template names amd64 kernel/header packages; swap in arm64 on
# Apple Silicon.
PRESEED="$WORKDIR/debian_server_preseed.cfg"
awk -v arch="$ARCH" '{ gsub(/-amd64/, "-" arch); print }
     /pkgsel\/install-language-support/ {
         print "tasksel tasksel/first multiselect standard, ssh-server"
     }' "$STOCK_TEMPLATE" > "$PRESEED"
grep -q "^tasksel tasksel/first" "$PRESEED" \
    || die "Could not add the server task to $STOCK_TEMPLATE (template changed?)."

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

# NAT networking, with Mac port $SSH_PORT forwarded to the VM's SSH port.
VBoxManage modifyvm "$VM_NAME" \
    --cpus "$VM_CPUS" --memory "$VM_RAM" \
    --graphicscontroller vmsvga --vram 16 \
    --nic1 nat --nictype1 82540EM --nat-pf1 "ssh,tcp,127.0.0.1,${SSH_PORT},,22" \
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

echo ">> Starting unattended install (headless) ..."
SECONDS=0   # bash's built-in timer
VBoxManage unattended install "$VM_NAME" \
    --iso="$ISO" \
    --user="$VM_USER" --password-file="$PWFILE" \
    --full-user-name="$VM_FULLNAME" \
    --hostname="$VM_HOSTNAME" \
    --locale="$VM_LOCALE" --time-zone="$VM_TZ" \
    --no-install-additions \
    --script-template="$PRESEED" \
    --start-vm=headless

echo ">> Installing in the background. To watch it, run:"
echo "   VBoxManage startvm \"$VM_NAME\" --type separate"

if [[ "$WAIT_FOR_SSH" == "yes" ]]; then
    echo ">> Waiting for SSH on 127.0.0.1:${SSH_PORT} - this can take 10 to 15 minutes or more ..."
    for (( i = 0; i < 360; i++ )); do        # up to 60 minutes
        if ssh_is_up; then
            echo
            printf '>> Server is up! Install finished in %dm %02ds.\n' $((SECONDS / 60)) $((SECONDS % 60))
            break
        fi
        printf '.'
        sleep 10
    done
fi

cat <<MSG

>> Log in with:  ssh -p ${SSH_PORT} ${VM_USER}@127.0.0.1
   User: $VM_USER  (member of sudo)   Hostname: $VM_HOSTNAME
   Stop the server:   VBoxManage controlvm "$VM_NAME" acpipowerbutton
   Start it again:    VBoxManage startvm "$VM_NAME" --type headless
MSG
