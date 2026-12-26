# Venz V10L and Omamobile: findings (2026-12-26)

[V] = read from the box or from source. [I] = inferred, still to check.
Raw captures and photos are in `.scratch/` (git-ignored: they hold MACs and a serial number).

## The box
- [V] Label "V10"; Android model `V10L`, board `p211`, platform `gxl`, Android 6.0.1, kernel 3.14.29, build 20181115, test-keys.
- [V] SoC is an Amlogic S905L (GXL): the stock kernel logs chip version `21:C - C2:0`, and mainline `meson-gx-socinfo.c` maps major 0x21, package 0xc0 to S905L.
- [V] Cortex-A53, 4 cores, up to 2.016 GHz as Android lists it. 64-bit kernel, 32-bit Android userspace.
- [V] RAM: 1 GiB (1011712 kB managed by the stock kernel, 837368 kB left for Android). eMMC: 7634944 KiB, `data` is 5148672 KiB.
- [V] GPU: Mali-450 MP, OpenGL ES 2.0. HDMI running at 1080p60.
- [V] Wi-Fi: SDIO 024c:8179, vendor driver `rtl8189es`. Ethernet: RMII, PHY at address 8.
- [V] Single set of partitions (no A/B): bootloader, reserved, cache, env, logo, recovery, rsv, tee, crypt, misc, instaboot, boot, system, data.
- [V] adb over the network works on port 5555, as the `shell` user. `su 0 <cmd>` gives root without a prompt.

## Against Omamobile
- [V] Hyprland (main, `src/render/OpenGL.cpp`) asks for GLES 3.2, then 3.0, then aborts. Mesa's lima driver for Mali-4xx targets GLES 2.0 and says the hardware can't do 3.x. So Hyprland can't use this GPU.
- [V] The only way left to start Hyprland is software rendering (llvmpipe). The Pixel 4 port has run a desktop that way. Speed and memory on this box: not measured.
- [V] Mainline has GXL/S905L device trees (`meson-gxl-s905x-p212`, `meson-gxlx-s905l-p271`) and arm64 defconfig enables the Meson display, eMMC, Ethernet PHY and lima drivers.
- [V] No Amlogic or TV-box port, issue or PR found in the org. Its scope is "mobile devices", its boot tooling is fastboot/Android boot images.
- [V] Mainline has no `rtl8189es` driver directory; LibreELEC's maintainer said in 2022 that SDIO RTL8189 needs an out-of-tree driver.

## Others' results on a V10 (LibreELEC thread 25535, 2022, unresolved)
- LibreELEC booted from microSD with the p212 device tree. Wi-Fi didn't work; USB keyboard and IR remote were unreliable between builds.

## Unknown
- Whether this U-Boot has `booti`, and where the UART pads are.

## Booting from SD (from the box's own U-Boot env)
- [V] Holding the reset/upgrade key (GPIOAO_2) for 3 s at power-on runs `update`: USB burning mode, then `aml_sdc_burn.ini` on SD, then `recovery_from_sdcard`.
- [V] `recovery_from_sdcard` reads the SD card's FAT partition: it runs `aml_autoscript` if present, else boots `recovery.img` with `dtb.img`. Neither step calls `saveenv`, so our files decide whether eMMC changes.
- [V] Without an SD or USB stick it falls through to stock recovery on eMMC.
- [V] Never put an `aml_sdc_burn.ini` on the card: that is Amlogic's eMMC flashing path.

## Backup
- Partition images with matching MD5s are in `backup/stock/` (git-ignored), log in `backup/stock/log.txt`. `data`, `cache` and the RPMB are not in it.
- Vendor device tree, unpacked: `backup/dt/`.

## Plan: Arch Linux ARM from microSD
1. `sd/build` makes `.scratch/venz-sd.img`: FAT boot partition plus ext4 root, from the signed Arch Linux ARM tarball.
2. `sd/aml_autoscript.cmd` loads the kernel (`KERNEL`, a uImage at 0x1200000) and `venz.dtb`, then runs `bootm`. No initrd, no `saveenv`. LibreELEC uses the same uImage + `bootm` method.
3. Device tree: `meson-gxl-s905x-p212` with the eMMC node disabled, so Arch can't touch Android's storage, and 1 GiB of memory.
4. Start it with the reset key held at power-on, or `adb reboot update` from Android (not tried yet). A normal power-on still starts Android.
5. Ethernet first; Wi-Fi later if at all.

## First boot (2026-12-26)
- [V] Arch Linux ARM, kernel 7.4.0-4, boots from microSD with the reset key held at power-on. No TV connected. The stock U-Boot accepts our unsigned kernel.
- [V] Ethernet, SSH, SD, zram and the root resize work; no failed units. 776 MB of RAM usable, 99 MB used at idle.
- [V] eMMC does not show up in Linux, as intended.
- [V] U-Boot overwrites the MAC in our device tree with its default `ethaddr`, so the box gets a different DHCP address than under Android.
- [V] Errors logged: lima finds no `mali` regulator; the Bluetooth chip the p212 tree describes does not answer.
- Not tested at that point: HDMI, GPU, IR remote, USB, audio, Wi-Fi, `reboot update` from Android, a reboot from Arch.

## Found later (2026-12-26)
- [V] A Venz V10 device tree exists (unifreq/linux-6.18.y). Its front light (GPIODV_24) and audio amplifier (GPIOH_5) pins match this box's Android device tree. It says 2 GiB of RAM; this box has 1 GiB.
- [V] An rtw88 series for the RTL8189E family is under review (v6, 2026-12-21). It leaves out this chip's ID, 024c:8179, pending hardware tests.
- [V] The out-of-tree 8189es driver compiles for 7.4.0-4-aarch64-ARCH. Not loaded on the box yet.

## On the internal storage (2026-12-26)
- [V] `fw_setenv` changed only `bootcmd`; U-Boot accepts it and starts our script without the reset key. U-Boot saves `outputmode` by itself (HDMI or AV).
- [V] `fatload mmc 1` reads a FAT partition on the eMMC. Arch boots from it, with the kept areas unchanged. Tested with and without the card.
- [V] 8189es works on the box: WPA2, 2442 MHz, 72 Mbit/s link. The chip gives no address of its own; the driver makes one up at each load and ignores locally administered ones given in `rtw_initmac`.
- [V] systemd sees the Ethernet driver as `st_gmac`. Flow control is off with our `.link` file.
- [I] The LAN stalls came from the powered-off box sending pause frames: they fit the counters and the timing, but weren't captured from the box itself.

- [V] The V10L device tree boots: 4 lights, the button, two sound devices, no Bluetooth errors, 776 MB usable.

## Sources
- https://github.com/omamobile/omamobile (README, CONTRIBUTING, docs/DEVICES.md)
- https://github.com/hyprwm/Hyprland/blob/main/src/render/OpenGL.cpp
- https://docs.mesa3d.org/drivers/lima.html
- https://forum.libreelec.tv/thread/25535-venz-v10-s905l-bring-up/
- https://androidtvbox.eu/venz-v10-review-android-tv-box-powered-amlogic-s905/
