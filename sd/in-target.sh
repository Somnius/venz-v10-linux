#!/bin/bash
# Runs inside the arm64 container made from the Arch Linux ARM tarball.
set -euo pipefail
pacman-key --init >/dev/null 2>&1; pacman-key --populate archlinuxarm >/dev/null 2>&1
cp -a --no-preserve=ownership /overlay/. /
cp /mac /etc/venz-mac
chmod 755 /usr/local/sbin/venz-*
pacman -Syu --noconfirm --needed --disable-sandbox uboot-tools dtc zram-generator
[ -s /boot/KERNEL ] && [ -s /boot/venz.dtb ] || /usr/local/sbin/venz-boot-update
systemctl enable venz-grow-root.service sshd systemd-networkd systemd-resolved systemd-timesyncd
for h in /root /home/alarm; do install -d -m700 "$h/.ssh"; install -m600 /key.pub "$h/.ssh/authorized_keys"; done
chown -R alarm:alarm /home/alarm/.ssh
ln -sf /usr/share/zoneinfo/Europe/Athens /etc/localtime
rm -f /etc/ssh/ssh_host_* /boot/*.old; : > /etc/machine-id
rm -rf /var/cache/pacman/pkg/* /var/log/journal/*
pacman -Q linux-aarch64 systemd openssh uboot-tools; sshd -t 2>&1 | grep -v 'no hostkeys' || true
