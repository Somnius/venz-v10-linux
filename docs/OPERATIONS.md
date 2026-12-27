# Running and changing the box

Commands for an installed box. `<box>` is its address, or `venz.local` where mDNS works.

**Before anything that restarts the box or touches the kernel, device tree, Wi-Fi or `/boot`:** have the rescue card, the toothpick and someone next to the box.

- [Is it healthy?](#is-it-healthy)
- [Before a restart](#before-a-restart)
- [Copy a change to the box](#copy-a-change-to-the-box)
- [A way back that runs by itself](#a-way-back-that-runs-by-itself)
- [Updates](#updates)
- [New kernel](#new-kernel)
- [New device tree](#new-device-tree)
- [Wi-Fi](#wi-fi)
- [Print server](#print-server)
- [Dashboard](#dashboard)
- [Remote](#remote)
- [Tests still to do](#tests-still-to-do)
- [Rescue](#rescue)

## Is it healthy?

```bash
ssh root@<box> '
  tr -d "\0" < /proc/device-tree/model; echo
  uname -r; findmnt -no PARTUUID /; findmnt -no SOURCE /boot
  systemctl --failed --no-legend; df -h / /boot; free -m
  systemctl is-active sshd venz-wifi cups avahi-daemon venz-dashboard
  ip -4 -br addr; dmesg -l err,crit,alert | tail'
```

Good looks like this: `Venz V10L`, root on `56454e5b-02`, `/boot` mounted, no failed units, five times `active`, about 130 MB of memory used.

`venz-wifi` says `active` even when Wi-Fi is off, because it only starts the connection. Look for an address on `wlan0`.

These lines in the log are known and harmless so far: `lima ... no regulator (mali) found`, `dwc2 ... using dummy regulator`, and `meson_vdec: module is from the staging directory`.

## Before a restart

This reads what decides whether the box comes back with Wi-Fi:

```bash
ssh root@<box> '
  k=$(pacman -Q linux-aarch64); echo "installed: $k, running: $(uname -r)"; ls /usr/lib/modules
  for m in /usr/lib/modules/*; do modinfo -k ${m##*/} -F vermagic 8189es; done
  cmp -i 64:0 /boot/KERNEL /boot/Image && echo "kernel file ok"
  fdtget /boot/venz.dtb / model; fdtget /boot/venz.dtb /soc/apb@d0000000/mmc@70000 status
  ls -l /boot/venz_boot; grep 56454e5b-01 /etc/fstab; grep ^IgnorePkg /etc/pacman.conf
  pgrep -x pacman && echo "WAIT: pacman is running"; true'
```

The driver has to be there for the **installed** kernel, `mmc@70000` (the Wi-Fi slot) must say `okay`, and nothing may be missing.

## Copy a change to the box

Change it in the repo first, then copy only the files you changed, with their paths:

```bash
tar -C sd/overlay -cf - usr/local/sbin/venz-wifi |
  ssh root@<box> 'tar -m --no-same-owner --keep-directory-symlink -C / -xf -'
```

**Don't copy the whole `sd/overlay`.** Its `/etc/fstab` is for the card and would mount the wrong `/boot`.

Then make the change take effect:

| Changed | Run on the box |
|---|---|
| a systemd unit | `systemctl daemon-reload`, then restart that unit |
| `venz-wifi`, `/boot/wifi.txt` | `systemctl restart venz-wifi`. This drops your SSH session for a moment if you're on Wi-Fi, and **for good if the file or script is wrong**. Use the way back below |
| `05-venz-ethernet.link` | restart the box |
| `logind.conf.d` | `systemctl reload systemd-logind` |
| `sshd_config.d` | `sshd -t && systemctl reload sshd`. Keep your session open and try a second login before you close it |
| `*.network` | `networkctl reload`. Can drop the connection |
| `modprobe.d/venz-wifi.conf` | restart the box |
| pacman hooks | nothing |
| `venz-boot-update` | nothing until it runs again. It rewrites the boot files, so treat it like a new kernel |
| `cups/` | copy the folder to `/root/cups` and run `/root/cups/setup` |
| remote buttons | `ir-keytable -c -w /etc/rc_keymaps/venz_v10.toml` |

Compare with `md5sum` on both sides when you're done. If a new image should have the change too, check that `sd/in-target.sh` installs it.

## A way back that runs by itself

For a change that can cut off Wi-Fi or SSH, let the box undo it after five minutes unless you stop it. Example for `venz-wifi`, **before** you copy the new one:

```bash
cp -p /usr/local/sbin/venz-wifi /root/venz-wifi.prev
systemd-run --unit=venz-undo --on-active=5min --timer-property=AccuracySec=1s \
  sh -c 'cp -p /root/venz-wifi.prev /usr/local/sbin/venz-wifi; systemctl restart venz-wifi'
```

Still in after the change? `systemctl stop venz-undo.timer`

The timer is gone after a restart. For anything that needs one (kernel, device tree, boot files, `fstab`, `.link`), the only way back is the rescue card and a person at the box.

## Updates

Run it detached, so a dropped connection can't stop it halfway:

```bash
systemd-run --unit=venz-update --collect pacman -Syu --noconfirm
journalctl -u venz-update -f
```

`IgnorePkg` leaves the kernel alone. When it's done, read what it says about `.pacnew` files, open a second SSH session to see that new logins work, and run the check from [Before a restart](#before-a-restart).

Arch doesn't support installing single packages after `pacman -Sy`. Update everything or nothing. `cups/setup` installs packages too, so update first.

## New kernel

**I haven't done this yet**, the steps come from reading the scripts. Do it standing next to the box, with the rescue card ready.

`7.4-4` is the kernel that runs now, called `7.4.0-4-aarch64-ARCH` on the box. Below, `<version>` is the new package version and `<name>` its long name.

1. **See what's new**, on the PC: open `http://mirror.archlinuxarm.org/aarch64/core/` in a browser and look for `linux-aarch64-headers`, not the `-rc` one.
2. **Keep the old driver and headers**, on the PC. The mirror may not have the old version later:
   ```bash
   cp -p .scratch/wifi/out/8189es.ko .scratch/wifi/out/8189es-7.4.0-4.ko
   ```
3. **Build the new driver**: `wifi/build <version>`. The `vermagic` line shows `<name>`. If it doesn't compile, stop. Nothing on the box has changed.
4. **Save the running kernel with its modules**, on the box. pacman deletes the old modules, and `KERNEL.old` alone starts without Wi-Fi:
   ```bash
   k=$(uname -r); mkdir -p /root/kernel-$k
   cp -a /usr/lib/modules/$k /root/kernel-$k/modules
   cp -p /boot/Image /boot/KERNEL /boot/venz.dtb /root/kernel-$k/
   ```
5. **Put the new driver in place before the kernel**:
   ```bash
   ssh root@<box> 'install -D -m644 /dev/stdin /usr/lib/modules/<name>/updates/8189es.ko' < .scratch/wifi/out/8189es.ko
   ```
6. **Update**: put a `#` before `IgnorePkg` in `/etc/pacman.conf`, update as [above](#updates), then remove the `#`. Don't restart `venz-wifi` from here on: the running kernel has lost its modules.
7. **Check**: `pacman -Q linux-aarch64` must be the version you built for. A newer one may have come out in between. Then `depmod <name>` and the check from [Before a restart](#before-a-restart). If anything is off, don't restart.
8. Restart, then the health check. Delete `/root/kernel-*` once you trust the new one.

**Back to the old kernel**, from the rescue card with the eMMC on `/mnt` ([how](#rescue)):

```bash
k=7.4.0-4-aarch64-ARCH; s=/mnt/root/kernel-$k
rm -rf /mnt/usr/lib/modules/$k; cp -a $s/modules /mnt/usr/lib/modules/$k
cp $s/Image $s/KERNEL $s/venz.dtb /mnt/boot/
```

A new major kernel can also change the device tree sources. `dt/build` uses the ones from 7.4.

## New device tree

```bash
dt/build                                                  # on the PC
ssh root@<box> 'cd /usr/local/share/venz && cp -p venz-v10l.dtb venz-v10l.dtb.good'
scp .scratch/dt/venz-v10l.dtb root@<box>:/usr/local/share/venz/
ssh root@<box> venz-boot-update
```

Then the check from [Before a restart](#before-a-restart), and restart.

**Way back**, from the rescue card with the eMMC on `/mnt`. Both files, or the next `venz-boot-update` brings the bad one back:

```bash
cp /mnt/boot/venz.dtb.old /mnt/boot/venz.dtb
cp /mnt/usr/local/share/venz/venz-v10l.dtb.good /mnt/usr/local/share/venz/venz-v10l.dtb
```

`venz-boot-update` replaces the `.old` files every time. Don't run it twice while you still need them.

## Wi-Fi

- Settings: `/boot/wifi.txt`, then `systemctl restart venz-wifi`
- What happened: `journalctl -u venz-wifi`. It never prints passwords.
- Signal and speed: `iw dev wlan0 link`
- Older settings: `/boot/wifi-backup/`
- Moving to another network with a card: [GUIDE.md, section 9](GUIDE.md#9-move-the-box-to-another-network-with-an-sd-card)

`wlan1` is a second interface the driver makes. Nothing uses it.

## Print server

Web page: `https://<box>:631`. The certificate warning is normal, because the box signs its own.

| To do | Run on the box |
|---|---|
| add a login that can print | `venz-print-user name` |
| add an admin | `venz-print-user name --admin` |
| change a password | the same command again |
| remove a login | `userdel name` |
| see printers and jobs | `lpstat -t` |
| check the settings after a change | `cupsd -t` |

For a new USB printer: plug it in, then `lpinfo -v` lists it. If it supports IPP over USB, `ipp-usb` should make it work without a driver. If it needs the maker's driver, check first that there's one for arm64.

Three things in the setup that look odd but have a reason:

- `root` is in the group `lpadmin`. Without it, `lpadmin` on the box itself gets "forbidden". Over the network the PAM rule still keeps root out.
- `/etc/pam.d/cups` only lets in people in the group `printers`. That keeps system accounts like `alarm` out, whatever their password is.
- `cups/setup` puts the project's `cupsd.conf` back. Changes made on the web page's settings form get lost, so make them in the repo.

After changing access rules, test them from another machine: no login, a wrong password, `root`, `alarm`, a printing login and an admin, each for printing and for settings. Use a disabled dummy printer, or CUPS answers "not found" before it ever checks the login.

## Dashboard

`venz-dashboard` runs a tmux dashboard on tty1 while an HDMI screen is connected: a thin top pane with the GPU frequency (`venz-gpu-freq`) and btop below. It restores the login prompt when it stops. It is part of the health check. To restart it after a change:

```bash
systemctl restart venz-dashboard
```

The btop settings are in `/etc/btop/btop.conf` and the console font in `/etc/vconsole.conf`. Both come from `sd/overlay`. How the font was built and why the settings are what they are: [GUIDE.md, section 14](GUIDE.md#14-console-font-and-hdmi-dashboard).

## Remote

The button list is the one published for the V10. To check it with a real remote:

```bash
ir-keytable -p nec,rc-5,rc-6,jvc,sony,sanyo,sharp       # listen to more than NEC
ir-keytable -t                                          # press each button once, Ctrl-C to stop
ir-keytable -c -w /etc/rc_keymaps/venz_v10.toml         # back to normal
```

Buttons that show a scancode but no key are missing from `sd/overlay/etc/rc_keymaps/venz_v10.toml`. The power button does nothing on purpose, because I don't know yet if the remote can turn the box on again.

## Tests still to do

Most of these need tools that aren't on the box yet: `pacman -Syu --needed alsa-utils evtest usbutils`.

| Test | How | Passes when |
|---|---|---|
| Wi-Fi from a real card | FAT32 card (not the rescue card), `wifi.txt` with the same network and another `COUNTRY`, restart the box | `/boot/wifi.txt` has the new country, the old file is in `wifi-backup` with a date |
| Network with the box off | cable straight to a PC, **not to the router**; `poweroff`, leave the power plugged in, watch the PC's pause counters (`ethtool -S <port>`) for a few minutes | the counters don't move and the link stays quiet |
| Sound | `aplay -l`, then a quiet test tone on each output with `speaker-test`; the outputs may need switching on in `alsamixer` first | you hear it |
| USB | a stick in each of the three ports, `lsblk` and `lsusb -t` | all three show it |
| Lights | write 1 and 0 to `/sys/class/leds/venz:*/brightness` | the right light changes |
| Reset button | `evtest` on `gpio-keys-polled`, press it | one press, one event |
| HDMI-CEC | `cec-ctl --playback`, then `cec-ctl -S` with a TV | the TV shows up |
| Graphics, video | `kmscube`, then a 1080p H.264 file | smooth, no errors in `dmesg` |
| Real printer | see above | a page comes out |
| Fresh card image | build it, write it to a second card (not the rescue card), fill in `wifi.txt` on its FAT partition, start it with the reset button | the health check passes with root on `56454e5a-02`. `cups` and `avahi-daemon` aren't in the image |

Update the table in the README and the list at the end of the guide when one of these is done.

## Rescue

Put the rescue card in, hold the reset button, plug the power in, count to 10, let go. The box then runs from the card.

The card has its own system and its own `/boot/wifi.txt`. It gets on Wi-Fi only if that file has the current network. If it doesn't, use a screen and a USB keyboard, or a cable straight to a PC. Its address can be different.

Find and mount the internal storage:

```bash
findmnt -no PARTUUID /          # must say 56454e5a-02, the card
D=; for b in /sys/block/mmcblk?; do [ "$(cat $b/device/type)" != MMC ] || D=/dev/${b##*/}; done; echo "$D"
mount ${D}p2 /mnt && mount ${D}p1 /mnt/boot
```

Fix what's broken, `umount -R /mnt`, `poweroff`, take the card out, start.

**Don't run `emmc/install` here.** It can't tell a working system from an old one and formats both partitions.

More in [GUIDE.md, section 12](GUIDE.md#12-if-it-doesnt-start).
