#!/bin/bash
# Runs inside the arm64 container made from the Arch Linux ARM tarball.
set -euo pipefail
pacman-key --init >/dev/null 2>&1; pacman-key --populate archlinuxarm >/dev/null 2>&1
cp -a --no-preserve=ownership /overlay/. /
cp /mac /etc/venz-mac
chmod 755 /usr/local/sbin/venz-*
[ ! -s /dt/venz-v10l.dtb ] || install -m644 /dt/venz-v10l.dtb /usr/local/share/venz/venz-v10l.dtb
pacman -Syu --noconfirm --needed --disable-sandbox --overwrite etc/rc_maps.cfg uboot-tools dtc zram-generator iw wpa_supplicant wireless-regdb ethtool v4l-utils btop tmux
cp /overlay/etc/rc_maps.cfg /etc/rc_maps.cfg
[ -s /boot/KERNEL ] && [ -s /boot/venz.dtb ] || /usr/local/sbin/venz-boot-update
# the Wi-Fi driver only fits one kernel version: hold the kernel back while it's in use
if [ -s /wifi/8189es.ko ]; then
  v=$(modinfo -F vermagic /wifi/8189es.ko | cut -d' ' -f1); [ -d "/usr/lib/modules/$v" ] || { echo "8189es.ko is for $v, not for this kernel" >&2; exit 1; }
  install -D -m644 /wifi/8189es.ko "/usr/lib/modules/$v/updates/8189es.ko"; depmod "$v"
  sed -i 's/^#\?IgnorePkg *=.*/IgnorePkg   = linux-aarch64 linux-aarch64-headers/' /etc/pacman.conf
fi
cp /usr/local/share/venz/wifi.txt /boot/wifi.txt
systemctl enable venz-grow-root.service venz-ethernet-off.service venz-wifi.service venz-wifi-backup-date.service venz-dashboard.service sshd systemd-networkd systemd-resolved systemd-timesyncd
for h in /root /home/alarm; do install -d -m700 "$h/.ssh"; install -m600 /key.pub "$h/.ssh/authorized_keys"; done
chown -R alarm:alarm /home/alarm/.ssh
ln -sf /usr/share/zoneinfo/Europe/Athens /etc/localtime
rm -f /etc/ssh/ssh_host_* /boot/*.old; : > /etc/machine-id
rm -rf /var/cache/pacman/pkg/* /var/log/journal/*
pacman -Q linux-aarch64 systemd openssh uboot-tools; sshd -t 2>&1 | grep -v 'no hostkeys' || true
