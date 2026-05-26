#!/bin/bash

set -e

if [ "$EUID" -ne 0 ]; then
    echo "Run with sudo"
    exit 1
fi

echo "=== Universal Windows 11 PXE x86_64 Setup ==="

read -p "Network interface (example: eth0,enp3s0): " IFACE
read -p "Full path to Windows ISO: " ISO

mkdir -p /srv/tftp/boot
mkdir -p /srv/tftp/sources
mkdir -p /srv/win11
mkdir -p /mnt/winiso

echo "[*] Detecting package manager..."

if command -v pacman >/dev/null; then
    pacman -Sy --noconfirm dnsmasq samba wget ipxe

elif command -v apt >/dev/null; then
    apt update
    apt install -y dnsmasq samba wget ipxe

elif command -v dnf >/dev/null; then
    dnf install -y dnsmasq samba wget ipxe-bootimgs

elif command -v zypper >/dev/null; then
    zypper install -y dnsmasq samba wget ipxe

else
    echo "Unsupported distro"
    exit 1
fi

echo "[*] Mounting ISO..."

mount -o loop "$ISO" /mnt/winiso

echo "[*] Copying Windows files..."

cp -r /mnt/winiso/* /srv/win11/

echo "[*] Downloading wimboot..."

wget -O /srv/tftp/wimboot \
https://github.com/ipxe/wimboot/releases/latest/download/wimboot

echo "[*] Finding x86_64 EFI loader..."

EFI_FILE=$(find /usr -type f \( -name "ipxe.efi" -o -name "snponly.efi" \) 2>/dev/null | head -1)

if [ -z "$EFI_FILE" ]; then
    echo "Could not find ipxe EFI file"
    exit 1
fi

echo "Found: $EFI_FILE"

cp "$EFI_FILE" /srv/tftp/ipxe.efi

echo "[*] Copying Windows boot files..."

cp /srv/win11/boot/bcd /srv/tftp/boot/BCD
cp /srv/win11/boot/boot.sdi /srv/tftp/boot/
cp /srv/win11/sources/boot.wim /srv/tftp/sources/

echo "[*] Creating iPXE script..."

cat >/srv/tftp/boot.ipxe <<EOF
#!ipxe

kernel wimboot
initrd boot/BCD BCD
initrd boot/boot.sdi boot.sdi
initrd sources/boot.wim boot.wim
boot
EOF

echo "[*] Configuring dnsmasq..."

cat >/etc/dnsmasq.conf <<EOF
port=0
interface=$IFACE
enable-tftp
tftp-root=/srv/tftp

dhcp-range=192.168.1.100,192.168.1.150,12h

dhcp-match=set:efi-x64,option:client-arch,7
dhcp-boot=tag:efi-x64,ipxe.efi
EOF

echo "[*] Configuring Samba..."

cat >/etc/samba/smb.conf <<EOF
[global]
workgroup=WORKGROUP
map to guest = Bad User

[win11]
path=/srv/win11
browseable=yes
read only=yes
guest ok=yes
EOF

echo "[*] Starting services..."

systemctl restart dnsmasq || true
systemctl restart smb || true
systemctl restart nmb || true

systemctl enable dnsmasq || true
systemctl enable smb || true
systemctl enable nmb || true

IP=$(ip route get 1.1.1.1 | awk '{print $7; exit}')

echo
echo "====================================="
echo "PXE READY"
echo "Server IP: $IP"
echo
echo "Gigabyte PC:"
echo "Delete -> Enable Network Stack"
echo "Enable PXE"
echo "Enable UEFI"
echo "F12 -> UEFI PXE"
echo
echo "Inside WinPE:"
echo "wpeinit"
echo "net use Z: \\\\$IP\\win11"
echo "Z:"
echo "setup.exe"
echo "====================================="
