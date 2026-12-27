# From Android TV box to Arch Linux server, step by step

This is how my Venz V10L went from Android 6 to Arch Linux ARM on its own storage, with the commands I used, what went wrong and how to get back in if it breaks.

Everything here was done on one box. Other V10 boxes can have different hardware inside, so compare yours at every step. The scripts stop when something doesn't match mine.

- [1. What you need](#1-what-you-need)
- [2. Look at the box and back it up](#2-look-at-the-box-and-back-it-up)
- [3. How the box starts](#3-how-the-box-starts)
- [4. Build the card](#4-build-the-card)
- [5. First start from the card](#5-first-start-from-the-card)
- [6. Let the box start Linux by itself](#6-let-the-box-start-linux-by-itself)
- [7. Install to the internal storage](#7-install-to-the-internal-storage)
- [8. Wi-Fi](#8-wi-fi)
- [9. Move the box to another network with an SD card](#9-move-the-box-to-another-network-with-an-sd-card)
- [10. The device tree](#10-the-device-tree)
- [11. The network that died when the box was off](#11-the-network-that-died-when-the-box-was-off)
- [12. If it doesn't start](#12-if-it-doesnt-start)
- [13. Print server](#13-print-server)
- [14. Console font and HDMI dashboard](#14-console-font-and-hdmi-dashboard)
- [15. What's tested and what isn't](#15-whats-tested-and-what-isnt)

## 1. What you need

- the box, its power supply and a toothpick for the reset hole
- a microSD card of 8 GB or more that can be erased
- a Linux PC with Docker (with arm64 emulation), `gpg`, `curl`, `adb`, `cpp`, `git` and an SSH key
- a network cable for the first start
- an HDMI screen helps, but I did the first start without one

## 2. Look at the box and back it up

In Android, open the developer options, turn on USB debugging, and connect over the network. My box listens on port 5555:

```bash
adb connect <box address>:5555
adb shell getprop ro.product.board      # p211 on mine
adb shell su 0 id                       # root without a prompt on mine
```

Copy every partition before changing anything, and compare checksums with the box:

```bash
mkdir -p backup/stock
for p in bootloader reserved env logo recovery rsv tee crypt misc instaboot boot system; do
  adb exec-out "su 0 sh -c 'busybox gzip -1 -c < /dev/block/$p'" > backup/stock/$p.img.gz
  adb shell "su 0 md5sum /dev/block/$p" </dev/null
  gzip -dc backup/stock/$p.img.gz | md5sum
done
```

The two sums must be the same for each partition. I also saved the two hardware boot partitions. `data` (apps, logins) and `cache` aren't in my backup. Keep a copy on another machine, and don't publish it, because it holds the box's keys and MAC address.

## 3. How the box starts

Amlogic's own U-Boot stays where it is and starts Linux. It isn't replaced or chainloaded. What matters in its settings:

- `preboot` runs first. If the reset button is held for about 3 seconds, it runs `update`. That tries USB flashing, then an SD flashing file, then **`aml_autoscript` from the FAT partition of the SD card**.
- `bootcmd` runs after that. On the stock box it is `run storeboot`, which starts Android.

So there are two ways in. The reset button always reaches the card, whatever `bootcmd` says. That's the rescue path, and nothing here touches it.

The kernel goes in as an uncompressed uImage with load and entry address `0x1200000`. The script loads it at `0x14000000`, the device tree at `0x1000000`, and runs `bootm`. There's no initramfs.

**Never put a file called `aml_sdc_burn.ini` on the card.** With the reset button held, U-Boot would use it to flash the internal storage.

## 4. Build the card

```bash
sd/fetch                                  # Arch Linux ARM, signature checked
wifi/build                                # Wi-Fi driver for the box's kernel
dt/build                                  # device tree for the V10L
VENZ_MAC=aa:bb:cc:dd:ee:ff sd/build       # the box's own MAC; makes .scratch/venz-sd.img
```

Check which disk your card is with `lsblk`, then write it. This erases the card:

```bash
sudo dd if=.scratch/venz-sd.img of=/dev/sdX bs=4M conv=fsync status=progress
sudo cmp -n "$(stat -c %s .scratch/venz-sd.img)" .scratch/venz-sd.img /dev/sdX && echo OK
```

If your desktop mounted the card in between, `cmp` can stop at one changed byte in the FAT partition. Unmount it, write and compare again.

The card has a 512 MB FAT partition (`/boot`) and an ext4 root that grows to the whole card at the first start. SSH takes only your key. The console logins are Arch Linux ARM's defaults (`root`/`root`, `alarm`/`alarm`): change them.

## 5. First start from the card

1. Unplug the power. Put the card and the network cable in. Read [section 11](#11-the-network-that-died-when-the-box-was-off) before you use your main router.
2. Press the toothpick into the reset hole and hold it.
3. Plug the power in, count to 10, let go.
4. Look for a new device in your router. U-Boot sets a default MAC of its own on this path, so the box doesn't show up under the address Android had.
5. `ssh root@<address>`

Android is still there. Without the card, the box starts it as before.

## 6. Let the box start Linux by itself

From here on you change the internal storage. All commands run on the box, started from the card.

Copy the scripts over and install the FAT tools:

```bash
scp -r emmc root@<address>:/root/         # on the PC
pacman -S dosfstools                      # on the box
```

`emmc/common.sh` holds the values of my box. Read yours and compare before you change them:

```bash
# the internal storage: the one that says MMC, a card says SD
D=; for b in /sys/block/mmcblk?; do [ "$(cat $b/device/type)" != MMC ] || D=/dev/${b##*/}; done; echo "$D"
blockdev --getsize64 $D                                                   # SIZE
dd if=$D bs=512 skip=1 count=8191 status=none | md5sum                    # BLMD5, the bootloader
dd if=$D bs=1M skip=36 count=1 status=none | head -c 3                    # must say MPT
```

`ENVMD5` covers all of U-Boot's settings except `outputmode`, which U-Boot changes by itself between HDMI and AV. The line that computes it is in `emmc/set-boot`.

Give the card a script for the new way of starting:

```bash
cd /root/emmc
sed "s/@DEV@/0/g; s/@ROOT@/56454e5a-02/" venz_boot.in > /tmp/venz_boot.txt
mkimage -A arm -T script -C none -n venz -d /tmp/venz_boot.txt /boot/venz_boot
```

Then change one U-Boot setting, `bootcmd`:

```bash
./set-boot                                # dry run, leaves U-Boot's settings alone
./set-boot --write
```

It saves the old settings to `/root/env.before.bin`, writes the new `bootcmd`, reads it back and checks that nothing else changed. Copy that file to your PC. The new order is: `venz_boot` on the card, `venz_boot` on the internal storage, then the stock `storeboot`.

**If `fw_setenv` or `fw_printenv` ever says "Bad CRC", don't write.** It would replace everything with generic defaults, and the reset button path would be gone. Put the saved file back instead:

```bash
dd if=/root/env.before.bin of=$D bs=64K seek=10048 count=1 conv=notrunc,fsync
```

Now `reboot` without touching the button. `grep venz.via=bootcmd /proc/cmdline` tells you the new setting did it. Android is still intact at this point.

## 7. Install to the internal storage

**This erases Android.**

```bash
cd /root/emmc
./install                                 # dry run
nohup ./install --erase-android > /root/install.log 2>&1 &
tail -f /root/install.log
```

It took about 7 minutes. What goes where, in MiB:

| Offset | What | |
|---|---|---|
| sector 0 | MBR | new, the stock box has only zeros here |
| 0 to 108 | bootloader, vendor partition table | kept |
| 108 to 620 | FAT, `/boot` | was `cache` |
| 620 to 1356 | U-Boot settings at 628, logo, recovery, `tee` and others | kept |
| 1356 to the end | ext4, `/` | was `boot`, `system`, `data` |

Three details that matter:

- **Nothing may sit on 628 MiB.** U-Boot keeps its settings there, whatever the partition table says. Others lost their boot partition to this ([ophub #3558](https://github.com/ophub/amlogic-s9xxx-armbian/pull/3558)).
- **Root starts at the old `boot` partition**, not before it. That removes the Android kernel for good, and leaves `instaboot` alone, which the stock recovery may wipe.
- **The script compares the kept areas before and after**, also when it fails halfway. If it says a kept area changed, don't restart: write the backup back first.

For the first start I left the card in and told it to try the internal storage first, by putting this line at the top of the card's `venz_boot`:

```
if fatload mmc 1 0x1080000 venz_boot; then autoscr 0x1080000; fi
```

`findmnt /` shows where you are: PARTUUID `56454e5b-02` is the internal storage, `56454e5a-02` the card. After that I took the card out and it kept working.

A card set up this way is also the best rescue card: it stays out of the way in a normal start, and the reset button still starts it.

## 8. Wi-Fi

The chip is an RTL8189ES, 2.4 GHz only. Mainline Linux doesn't support it yet, so `wifi/build` compiles [jwrdegoede/rtl8189ES_linux](https://github.com/jwrdegoede/rtl8189ES_linux) plus [one open fix](https://github.com/jwrdegoede/rtl8189ES_linux/pull/150).

Put your network in `/boot/wifi.txt`:

```
SSID=my network
PASSWORD=my password
COUNTRY=GR
```

Write everything as it is, without quotes. It works with WPA2 and open networks. Then run `systemctl restart venz-wifi`, or restart the box. The password is stored as plain text, readable by root and by anyone who has the storage or the card in hand.

- **Kernel updates are on hold.** The driver fits exactly one kernel, so `linux-aarch64` and `linux-aarch64-headers` are in `IgnorePkg`. Updating the kernel without a new driver cuts the box off if Wi-Fi is its only way in. [How to do it](OPERATIONS.md#new-kernel)
- **The chip has no address of its own.** The driver makes up a new MAC at every start, so the router kept handing out new IPs. `venz-wifi` gives it a fixed one, made from the wired MAC. The driver ignores "locally administered" addresses, so it uses Realtek's `00:e0:4c` prefix.
- **Power saving is off** (`rtw_power_mgnt=0`), because this box is always plugged in.

## 9. Move the box to another network with an SD card

If the box moves somewhere with another Wi-Fi, you don't need a screen or a cable:

1. Take a card with a FAT32 or exFAT partition. Any normal card from a camera or phone will do.
2. Put a `wifi.txt` like the one above on it, either at the top or in a folder called `boot`.
3. Put it in the box and turn the power on.

What the box does:

1. It starts from its own storage as always. The card is only read, never written.
2. It tries the card's network and waits up to 45 seconds for a connection and an address.
3. **If that works**, the card's file replaces `/boot/wifi.txt`. The old one goes to `/boot/wifi-backup/` first.
4. **If it doesn't**, it goes back to the network it had and changes nothing.

You can take the card out once the box is online. If it stays in, nothing happens as long as it has the same network as the box.

The box has no clock battery, so it doesn't know the date until it's online. A new backup starts as `wifi_previous.txt` and gets its date when the time arrives, for example `wifi_2026-12-27_001500.txt`.

To go back to an old network, copy its file over `/boot/wifi.txt` and restart `venz-wifi`. `journalctl -u venz-wifi` says what happened, without showing passwords.

## 10. The device tree

The first starts used mainline's `meson-gxl-s905x-p212`, the reference board this box is based on. It was enough for storage, network and HDMI. [dt/meson-gxl-s905l-venz-v10l.dts](../dt/meson-gxl-s905l-venz-v10l.dts) adds what p212 doesn't know about:

| Part | Pin | From |
|---|---|---|
| Optical output | GPIOH_4 | Android's device tree |
| Power light | GPIODV_24 | Android's device tree and the V10 one |
| Standby light | GPIOAO_6 | Android's device tree |
| Network lights | GPIOAO_9, GPIOAO_3 | Android's device tree |
| Reset button | GPIOAO_2, low when pressed | U-Boot's settings |
| Memory | 1 GiB | the stock kernel log |

It also removes the Bluetooth chip, which this box doesn't have. The lights are in `/sys/class/leds/venz:*`.

`venz-boot-update` puts the kernel and device tree in the form U-Boot needs, and runs after every kernel update. To use a new device tree:

```bash
dt/build                                                               # on the PC
scp .scratch/dt/venz-v10l.dtb root@<address>:/usr/local/share/venz/    # on the PC
venz-boot-update && fdtget /boot/venz.dtb / model                      # on the box, then reboot
```

The last kernel and device tree stay in `/boot` as `KERNEL.old` and `venz.dtb.old`. U-Boot only uses them when the new files are missing, not when they're broken, so have the rescue card ready.

## 11. The network that died when the box was off

Twice my whole home network stopped while the box was switched off but still plugged in, with its cable in the router. Pulling the cable fixed it.

My PC's network card had counted **155 "pause" frames and only 2 "resume" ones**, and its own port had been stuck for 5 seconds. Pause frames are how Ethernet says "stop sending, I'm full". At 1 Gbit/s one of them can hold a port for up to 34 ms, so 155 add up to about 5 seconds.

What I think happens: with Linux gone but the power still on, the Ethernet chip keeps running with nobody emptying it, and keeps asking for pauses. I haven't captured the frames coming from the box itself, so that part is a guess.

What the image does about it:

- `05-venz-ethernet.link` turns flow control off. The driver calls itself `st_gmac` there, not `meson8b-dwmac`.
- `venz-ethernet-off.service` takes the port down at shutdown.

Flow control does show as off, but I haven't repeated the test with the box switched off on the router. The stock Android and the first seconds of a start aren't covered either. Until then, my box is on Wi-Fi. If you use the cable, unplug the box's power when it's off, or connect it straight to a PC for the first tests.

## 12. If it doesn't start

1. **Put the rescue card in, hold the reset button and plug the power in** for about 10 seconds. This starts Linux from the card, whatever is on the internal storage.
2. Find and mount the internal storage as in [OPERATIONS.md](OPERATIONS.md#rescue), and fix it there.
3. If only the device tree or kernel is bad, copy `venz.dtb.old` or `KERNEL.old` over the new file. The old kernel also needs its old modules, see [OPERATIONS.md](OPERATIONS.md#new-kernel).
4. If U-Boot's settings are damaged, write `env.before.bin` back as in [section 6](#6-let-the-box-start-linux-by-itself). These are the stock settings, so the box won't start Linux from its internal storage by itself until `bootcmd` is set again.

If the kernel starts and then crashes, the box restarts every 10 seconds. If it can't find its root partition, it waits forever. In both cases, use the card.

## 13. Print server

`cups/setup` installs CUPS with a login and encryption. Copy the folder to the box and run it:

```bash
scp -r cups root@<address>:/root/         # on the PC
/root/cups/setup                          # on the box
venz-print-user yourname --admin          # asks for a password; leave out --admin for people who only print
```

Then open `https://<address>:631`. The browser warns about the certificate, because the box signs its own.

| | Without a login | Printing login | Admin login |
|---|---|---|---|
| See the printers | yes | yes | yes |
| Print | no | yes | yes |
| Add printers, change settings | no | no | yes |

- Everything goes through TLS 1.2 or newer. Plain `http` gets turned away.
- Only the local network can connect.
- The logins are for printing only and can't be used for SSH or the console. `root` and `alarm` can't log in to CUPS, whatever their password is. That rule is in `/etc/pam.d/cups`.
- `ipp-usb` is there for newer USB printers that work without a driver. Many older ones need the maker's driver, which often only exists for x86 PCs.

## 14. Console font and HDMI dashboard

Two things make the HDMI console usable: a font that fits the screen, and a dashboard that takes over tty1 when a screen is plugged in.

### The font

The console font is JetBrains Mono, from the Nerd Fonts TTF (SIL OFL 1.1; on Arch the package is `ttf-jetbrains-mono-nerd-basic`, or download it from nerdfonts.com). The Linux console wants PSF2, so the TTF goes through two tools: `otf2bdf` turns it into a BDF bitmap, and `bdf2psf` turns that into PSF2.

```bash
otf2bdf -p 22 -r 96 -o jetbrainsmono.bdf JetBrainsMonoNerdFont-Regular.ttf
bdf2psf --fb jetbrainsmono.bdf \
  /usr/share/bdf2psf/standard.equivalents \
  /usr/share/bdf2psf/fontsets/Uni1.512+ascii.set+linux.set+useful.set \
  512 jetbrainsmono.psf
```

The result is 13×22 px glyphs, 512 positions, Unicode. Three things to know:

- `otf2bdf` exits with status 8 even when it worked. Check the output file, not the exit code.
- The sets are joined with `+`: `ascii.set`, `linux.set` and `useful.set` give ASCII, the Linux console symbols and the useful extras. Without `useful.set` the box and block characters btop draws are missing.
- `bdf2psf` needs the BDF's `AVERAGE_WIDTH` to be a multiple of 10. `otf2bdf` writes it in tenths of a point, so a size that lands off a multiple of 10 has to be adjusted before converting.

The font goes to `/usr/share/kbd/consolefonts/jetbrainsmono.psf` and is selected by `FONT=jetbrainsmono` in `/etc/vconsole.conf`. Both are in `sd/overlay`. tty1 is 147×49 with it.

### The dashboard

`venz-dashboard` (a script plus a systemd unit, both in `sd/overlay`) watches the HDMI connector `/sys/class/drm/card0-HDMI-A-1/status` every 5 s. When a screen is connected it masks `getty@tty1` and runs a tmux dashboard on tty1: a thin top pane with the GPU frequency and a large bottom pane with btop. It restores the login prompt when the dashboard exits or the screen is unplugged. meson-drm reports both directions (replug in ~2 s, unplug in up to ~30 s), so the 5 s poll is enough.

btop can't show custom values, so the GPU frequency gets its own pane. `venz-gpu-freq` reads `/sys/class/devfreq/d00c0000.gpu/cur_freq` (the Mali-450's devfreq node, the only one on this box) and prints it in MHz, refreshing every 5 s. The dashboard sizes the panes for tty1's 147×49: the GPU pane is 1 line, btop gets the other 47. tmux is started with `TERM=linux` because the systemd service has no `TERM` and tmux would fall back to `dumb`, which can't attach to the console.

btop reads `/etc/btop/btop.conf`. Two settings matter here:

- `graph_symbol = "tty"`: the font has no braille glyphs, so btop's default braille graphs would render as missing boxes. The `tty` symbol set uses three characters that work with most fonts.
- `shown_boxes = "cpu mem net proc gpu0"`: the GPU box is listed like pressing 5 in btop, but it shows no data on this box — btop is built with `GPU_SUPPORT=false` and the Mali-450 has no monitoring backend. It renders as an empty box.

Tested on the box: replug starts the dashboard in ~2 s with getty masked, unplug stops it and brings the login prompt back in ~30 s. The font renders cleanly on tty1. The GPU pane shows the current frequency (125 MHz idle, up to 744 MHz), and stopping the service kills the tmux session and restores getty with no stray processes.

## 15. What's tested and what isn't

Tested on the box:

- start from the card with the reset button, and by itself
- install to the internal storage, and start without a card
- Ethernet, SSH, Wi-Fi with WPA2
- HDMI text console at 1080p
- the HDMI dashboard and console font: a tmux dashboard on tty1 (GPU frequency pane over btop) when a screen is connected, JetBrains Mono in PSF
- the SD card network switch, with two simulated cards: a wrong password and a working network
- CUPS: right, wrong and default logins over the network, with a dummy printer
- the V10L device tree: it boots, and the lights, button and second sound output show up

Not tested yet:

- the network switch with a real card in the slot
- sound on any output, video playback, 3D graphics, HDMI-CEC
- a real printer
- USB devices, the IR remote, the button as a key, the lights by eye
- the network with the box switched off and cabled
- a fresh card image with the latest changes: the parts were tested on the installed system

If you have a V10 and try this, open an issue and tell me what's different.
