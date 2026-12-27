# venz-v10-linux

Arch Linux ARM on an old Venz V10 / V10L Android TV box, started by the box's own bootloader. No soldering, no serial cable, and it runs fine without a TV.

![fastfetch on the box: Arch Linux ARM, kernel 7.4, 141 of 777 MiB of memory in use](docs/fastfetch.png)

The plan for mine: a small, quiet box at home for digital signage, a print server and a few bots.

**Status: work in progress.** My V10L runs Arch from its internal storage, starts by itself and is on Wi-Fi.

**[The whole process, step by step](docs/GUIDE.md)**: backup, first start, install, Wi-Fi, and how to get back in.

## The box

| | |
|---|---|
| Chip | Amlogic S905L (GXL), 4x Cortex-A53 |
| Board | `p211` in Android, close to Amlogic's p212 reference |
| Memory | 1 GiB RAM, 8 GB eMMC |
| Graphics | Mali-450, OpenGL ES 2.0 |
| Network | 100 Mbit Ethernet, RTL8189ES Wi-Fi (SDIO `024c:8179`) |
| Ports | HDMI, AV, optical audio, 3x USB, microSD, IR remote |
| Bootloader | Amlogic's own U-Boot, left as it is |

There are V10 boxes with other hardware inside. Check yours before you use anything from here.

## What works

| Part | State |
|---|---|
| Boot from microSD | works |
| Ethernet, SSH | works |
| Boot from internal storage, no button needed | works, also without a card |
| Wi-Fi | works on 2.4 GHz with the out-of-tree driver |
| HDMI | text console works at 1080p |
| HDMI dashboard | tmux dashboard on tty1 while a screen is connected: GPU frequency pane over btop. Hotplug tested on the box: replug starts it in ~2 s, unplug stops it and brings the login prompt back. Console font is JetBrains Mono (converted to PSF), set in `/etc/vconsole.conf` |
| Graphics, HDMI-CEC | drivers load, not tested yet |
| Sound (HDMI, AV, optical) | all outputs show up, nothing played yet |
| USB | the hub shows up, no device tested yet |
| IR remote | published V10 button list loaded, not checked with the remote yet |
| Front lights, reset button as a normal key | show up, not tried by hand yet |
| Bluetooth | none found |
| Print server (CUPS) | runs with logins and encryption, no real printer tried yet |
| New Wi-Fi from an SD card | works with simulated cards, not tried with a real one yet |

With 776 MB usable it idles at about 100 MB. Hyprland won't run on the GPU, because it needs OpenGL ES 3.0.

## Start it from a microSD card

You need a PC with Docker (with arm64 emulation), `gpg`, `curl` and an SSH key. The card gets erased.

```bash
sd/fetch                                   # Arch Linux ARM, signature checked
wifi/build                                 # Wi-Fi driver
dt/build                                   # device tree for the V10L
VENZ_MAC=aa:bb:cc:dd:ee:ff sd/build        # the box's own MAC; makes .scratch/venz-sd.img
```

Write `.scratch/venz-sd.img` to the card with `dd` or any image writer. Then:

1. Put the card in the box and connect a network cable to a LAN port of your router.
2. Hold the reset button (the small hole) while you plug in the power, for about 10 seconds.
3. Find the box in your router's list and `ssh root@<address>`.

SSH only takes your key. The console logins are still Arch Linux ARM's defaults (`root`/`root`, `alarm`/`alarm`), so change them. The time zone is Europe/Athens, set in `sd/in-target.sh`.

Android isn't touched: take the card out and it starts as before.

**Never put a file called `aml_sdc_burn.ini` on the card.** With the reset button held, the bootloader would use it to flash the internal storage.

## Install to the internal storage

**This erases Android.** It worked on my box. Read [emmc/PLAN.md](emmc/PLAN.md) first. The scripts only accept my box: they check the storage size and the checksums of the bootloader and its settings, and stop if anything differs. Back up every partition before you change that.

The short version: keep the bootloader, its partition table and its settings byte for byte, put an MBR in the empty first sector, use the space Android had, and teach the bootloader to look for our boot script. The reset button plus the card stays as the way back.

## Wi-Fi

`wifi/build` builds [jwrdegoede/rtl8189ES_linux](https://github.com/jwrdegoede/rtl8189ES_linux) for the box's kernel, with one fix that isn't merged yet ([#150](https://github.com/jwrdegoede/rtl8189ES_linux/pull/150), a crash when moving between access points). Run it before `sd/build` and the image includes the driver.

Put your network in `wifi.txt` on the card's first partition (`/boot/wifi.txt` on the box) and it connects at every start. The driver only fits the kernel it was built for, so kernel updates are held back in `pacman.conf`.

Moving the box? Put a `wifi.txt` with the new network on any FAT card, put it in the slot and start the box. If that network works, the box keeps it. [How it works](docs/GUIDE.md#9-move-the-box-to-another-network-with-an-sd-card)

## If your network dies when the box is off

Twice my whole network stalled while the box was off but still plugged in with its network cable. My PC had counted 155 Ethernet "pause" frames and only 2 "resume" ones. So the image turns Ethernet flow control off and shuts the port down at power-off. I haven't retested it on the router with the box switched off yet.

## Files

- `sd/`: builds the microSD image
- `emmc/`: installs to the internal storage
- `wifi/`: builds the Wi-Fi driver
- `cups/`: print server with logins and encryption
- `dt/`: device tree for the V10L (`dt/build` compiles it)
- `docs/GUIDE.md`: the whole process, step by step
- `docs/ARCHITECTURE.md`: how it fits together and what must not be touched
- `docs/OPERATIONS.md`: health check, updates, printers, tests, rescue
- `docs/RESEARCH.md`: what I found out about the box, and how sure I am of it

## Related work

**This box and its relatives**
- [Venz V10 device tree](https://github.com/unifreq/linux-6.18.y/blob/main/arch/arm64/boot/dts/amlogic/meson-gxl-s905l-venz-v10.dts) and [remote keymap](https://github.com/unifreq/linux-6.1.y/blob/main/drivers/media/rc/keymaps/rc-venz-v10.c), in unifreq's kernel trees. The keymap is by Christian Hewitt.
- [Venz V10 bring-up on the LibreELEC forum](https://forum.libreelec.tv/thread/25535-venz-v10-s905l-bring-up/), the first Linux boot on a V10 I know of
- [S905L P271](https://github.com/torvalds/linux/blob/master/arch/arm64/boot/dts/amlogic/meson-gxlx-s905l-p271.dts) and [Xiaomi Mi Box 4](https://github.com/torvalds/linux/commit/36f28822232ae35d36ccd2587e333db1ac961ff7), S905L boards in mainline Linux
- [ophub/amlogic-s9xxx-armbian](https://github.com/ophub/amlogic-s9xxx-armbian), Armbian for many boxes like this one
- [7Ji/amlogic-s9xxx-archlinuxarm](https://github.com/7Ji/amlogic-s9xxx-archlinuxarm), Arch Linux ARM on Amlogic boxes (archived)

**Booting through the stock bootloader**
- [devmfc/amlogic-bootscripts-Armbian](https://github.com/devmfc/amlogic-bootscripts-Armbian) and [devmfc/debian-on-amlogic](https://github.com/devmfc/debian-on-amlogic), mainline Linux without a second U-Boot
- [Amlogic text offset regression](https://lists.infradead.org/pipermail/linux-amlogic/2020-November/008856.html), why the kernel goes in as a uImage
- [7Ji/ampart](https://github.com/7Ji/ampart), a tool for Amlogic's own partition table
- [ophub #3558](https://github.com/ophub/amlogic-s9xxx-armbian/pull/3558), why nothing may sit on the bootloader's settings at 628 MiB

**Wi-Fi**
- [rtl8189ES_linux #153](https://github.com/jwrdegoede/rtl8189ES_linux/pull/153), the build fix for Linux 7.4
- [rtw88 patches for the RTL8189E family](https://patchwork.kernel.org/project/linux-wireless/list/?series=1250340), under review for mainline. This box's chip ID is left out until someone tests it.
- [Qvy-png/gxl-wifi](https://github.com/Qvy-png/gxl-wifi), the same chip through `rtl8xxxu` (on hold)

**Graphics, video and sound**
- [ophub #3628](https://github.com/ophub/amlogic-s9xxx-armbian/issues/3628), Mali-450 clocks and the "no regulator (mali)" message
- [Mesa #12702](https://gitlab.freedesktop.org/mesa/mesa/-/issues/12702), blurry large textures on lima
- [Vero 4K device tree](https://github.com/torvalds/linux/blob/master/arch/arm64/boot/dts/amlogic/meson-gxl-s905x-vero4k.dts), a GXL box with optical audio wired up

**Signage and printing**
- [Anthias #2915](https://github.com/Screenly/Anthias/pull/2915), browser signage on 1 GB boards
- [waprint-oss](https://github.com/katsugtgz/waprint-oss), an x86 printer driver on an ARM TV box

## License

MIT for what's in this repo, except `wifi/*.patch`, which follows the driver's own license (GPL-2.0), the remote's button list (GPL-2.0+, from the kernel keymap by Christian Hewitt), the device tree in `dt/`, which is GPL-2.0+ or MIT like the kernel files it's based on, and the console font in `sd/overlay/usr/share/kbd/consolefonts/`, which is JetBrains Mono (SIL OFL 1.1, via the Nerd Fonts TTF) converted to PSF. "Venz" belongs to its owner; this is a hobby project with no connection to them.
