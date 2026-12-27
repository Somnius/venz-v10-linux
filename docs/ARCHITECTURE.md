# How it fits together

What runs on the box, where it lives and what must not be touched. The story of how it got there is in [GUIDE.md](GUIDE.md), day-to-day work in [OPERATIONS.md](OPERATIONS.md).

## From power to login

1. The chip starts Amlogic's own U-Boot from the internal storage (eMMC). I never replaced it.
2. U-Boot runs `preboot`. If the reset button is held, it runs `update`: USB flashing first, then an SD flashing file, then `aml_autoscript` from the SD card. **This is the rescue path.** It works whatever `bootcmd` says.
3. Otherwise it runs `bootcmd`, the one setting I changed. It looks for a script called `venz_boot` on the SD card (`mmc 0`), then on the eMMC (`mmc 1`), then runs the stock `storeboot`.
4. `venz_boot` loads `KERNEL` and `venz.dtb` from the same FAT partition and runs `bootm`. There's no initramfs. If one of the two files is missing, it tries `KERNEL.old` and `venz.dtb.old`. It can't tell when a file is there but broken.
5. Linux finds its root by PARTUUID and starts systemd.

| What | Address |
|---|---|
| Kernel file loaded at | `0x14000000` |
| Kernel runs at | `0x1200000` |
| Device tree | `0x1000000` |
| `venz_boot` | `0x1080000` |

`/proc/cmdline` has `venz.via=bootcmd` after a normal start, and doesn't after a reset button start.

## Storage

The eMMC is 7818182656 bytes. Offsets in MiB:

| Offset | What | Touch it? |
|---|---|---|
| sector 0 | MBR, disk id `56454e5b` | no |
| rest of 0 to 108 | bootloader, vendor partition table at 36 | **never** |
| 108 to 620 | p1, FAT32, `/boot` | yes |
| 620 to 1356 | U-Boot settings at 628, logo, recovery, `tee`, others | **never**, except `bootcmd` through `emmc/set-boot` |
| 1356 to the end | p2, ext4, `/` | yes |

The SD card has the same two partitions with disk id `56454e5a`. So `findmnt -no PARTUUID /` tells you where the system runs from: `56454e5b-02` is the eMMC, `56454e5a-02` the card.

The numbers `mmcblk0` and `mmcblk1` aren't a safe way to tell them apart. `/sys/block/<name>/device/type` says `MMC` for the eMMC and `SD` for a card.

## Two copies of the system

The eMMC and the rescue card each have their own complete Arch. A change on one doesn't reach the other.

The files in `sd/overlay/` are for the card image. The installer copies the running card system to the eMMC and changes what has to differ, so two files aren't the same on an installed box:

- `/etc/fstab` points to `56454e5b-01` on the eMMC. The one in the repo points to the card. **Don't copy it to an installed box.**
- `/boot/venz_boot` starts its own device, from the template `emmc/venz_boot.in`.

## What this project puts on the box

| Path on the box | From | What it does |
|---|---|---|
| `/usr/local/sbin/venz-boot-update` | `sd/overlay` | makes `KERNEL` and `venz.dtb` from the packaged kernel and the device tree |
| `/usr/local/share/venz/venz-v10l.dtb` | `dt/build` | device tree. Without it, `venz-boot-update` uses mainline's p212 |
| `/etc/pacman.d/hooks/*venz*` | `sd/overlay` | stop a kernel update if `/boot` isn't mounted, run `venz-boot-update` after one |
| `/usr/local/sbin/venz-wifi`, `venz-wifi.service` | `sd/overlay` | connects to the network in `/boot/wifi.txt`, tries an SD card's `wifi.txt` first |
| `/usr/local/sbin/venz-wifi-backup-date`, its service | `sd/overlay` | dates the Wi-Fi backups once the clock is right |
| `/usr/lib/modules/<kernel>/updates/8189es.ko` | `wifi/build` | Wi-Fi driver, for exactly one kernel |
| `/etc/modprobe.d/venz-wifi.conf` | `sd/overlay` | Wi-Fi power saving off |
| `/etc/modprobe.d/venz-wifi-mac.conf` | made by `venz-wifi` | fixed Wi-Fi address |
| `/etc/ssh/sshd_config.d/10-venz.conf` | `sd/overlay` | SSH with keys only |
| `/etc/systemd/network/10-wired.network`, `20-wifi.network` | `sd/overlay` | address by DHCP; the cable goes first when both work |
| `/etc/systemd/journald.conf.d/venz.conf`, `zram-generator.conf` | `sd/overlay` | log kept up to 100 MB, compressed swap in memory |
| `IgnorePkg` in `/etc/pacman.conf` | `sd/in-target.sh` | holds the kernel and its headers back |
| `/boot/venz_boot` | `emmc/venz_boot.in` | the boot script. `sd/build` doesn't make one, a new card starts through the reset button |
| `/etc/fw_env.config` | `emmc/set-boot`, `emmc/install` | where `fw_printenv` looks for U-Boot's settings. It has a fixed device name, so check it when a card is in |
| `/etc/venz-mac` | `sd/build` | the box's own wired address |
| `/etc/systemd/network/05-venz-ethernet.link` | `sd/overlay` | Ethernet flow control off |
| `venz-ethernet-off.service` | `sd/overlay` | takes Ethernet down at shutdown |
| `venz-grow-root.service` | `sd/overlay` | grows the card's root at the first start, then disables itself |
| `/etc/cups/`, `/etc/pam.d/cups`, `venz-print-user` | `cups/` | print server |
| `/etc/rc_keymaps/venz_v10.toml`, `/etc/rc_maps.cfg` | `sd/overlay` | remote control buttons |
| `/etc/systemd/logind.conf.d/venz.conf` | `sd/overlay` | the remote's power button does nothing |

`cups/` isn't part of the card image. It gets installed on a running box with `cups/setup`.

## Rules the design depends on

- **Kernel and Wi-Fi driver go together.** The driver loads on one kernel version only, so `linux-aarch64` and `linux-aarch64-headers` are in `IgnorePkg`. On a box that's only on Wi-Fi, a kernel without its driver means no way in over the network.
- **Nothing may be written at 628 MiB** except by `emmc/set-boot`. Its undo copy holds the stock settings: put back, the box no longer starts from the eMMC by itself.
- **No `aml_sdc_burn.ini` on any card.** With the reset button held, U-Boot would flash the eMMC with it.
- **The SD slot comes first at every start.** A card with a `venz_boot` on it decides what starts.
- **`/boot` is FAT.** It has no file permissions of its own. The mount option `umask=0077` keeps `wifi.txt` readable by root only, and only while it's mounted.
- **The box has no clock battery.** The time is wrong until the network is up.
- **SSH takes keys only.** CUPS has its own logins, limited to the group `printers`.
