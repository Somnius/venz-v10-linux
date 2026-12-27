# Arch on the Venz V10L's internal storage

Goal: Android goes, Arch boots from eMMC at power-on, headless. The vendor U-Boot stays, because it is what starts Linux.

## Facts (read from the box)
- S905L (GXL), 1 GiB RAM, eMMC 7818182656 bytes. Vendor U-Boot boots our kernel from microSD today: `aml_autoscript` does `fatload mmc 0` + `bootm` (kernel uImage loaded at 0x14000000, runs at 0x1200000, dtb at 0x1000000).
- eMMC user area: sector 0 is all zeros, bootloader (BL2 `@AML`) starts at sector 1 and its last nonzero byte is below 2 MiB. boot0 is identical to the first 4 MiB of the user area.
- Vendor partition table (`MPT`) is at 36 MiB, not an MBR/GPT. Offsets in MiB: bootloader 0-4, reserved 36-100, cache 108-620, env 628-636, logo 644-676, recovery 684-716, rsv 724-732, tee 740-748, crypt 756-788, misc 796-828, instaboot 836-1348, boot 1356-1388, system 1396-2420, data 2428-7456.
- U-Boot env: one copy at 628 MiB, size 0x10000, CRC32 verified on the backup. `bootcmd=run storeboot`. `preboot` separately checks the reset key and then runs `update`, which tries USB burning and then `aml_autoscript` from the SD card.
- `storeboot=if imgread kernel boot ${loadaddr}; then bootm ${loadaddr}; fi;run update;`
- Backups with matching MD5 exist for every vendor partition except cache and data.

## Layout on eMMC
- MBR in sector 0, disk id 0x56454e5b.
- p1 FAT32 108-620 MiB (old cache), mounted at /boot.
- p2 ext4 1356 MiB to the end (old boot, system, data), root. It starts at `boot` so that `storeboot` fails for good, and leaves `instaboot` alone because the stock `recovery_from_flash` runs `wipeisb`, which may write there.
- Kept byte for byte: sectors 1 up to 108 MiB, and 620-1356 MiB except the env.

## Steps (all done on 2026-12-26)
1. On the card, over SSH: new `venz-boot-update` (leaves the eMMC on), `dosfstools`, and a card copy of `venz_boot` (device 0, root 56454e5a-02). Start with the reset key once. Check the eMMC shows up and `dmesg` has no mmc errors.
2. `emmc/set-boot` (dry run), then `--write`. Changes `bootcmd` only, reads it back, compares every other variable. Copy `/root/env.before.bin` off the box.
3. Reset key + card: shows the way back still works. Check `bootcmd` survived.
4. Plain power-on with the card: `venz.via=bootcmd` in /proc/cmdline proves U-Boot accepted our env and the new `bootcmd` starts the card. Android is still there up to this point.
5. `emmc/install` (dry run), then `--erase-android`. Compares the kept areas with their checksums on every exit, also after an error.
6. With the card in, a temporary card `venz_boot` tries `mmc 1` first and the card second. `findmnt /` showing 56454e5b-02 proves the eMMC boots, with the card still as the net.
7. Power on without the card. The card keeps the `venz_boot` from step 6: internal storage first, itself second.

## Way back
- Reset key + card: `preboot` runs it before `bootcmd`, whatever `bootcmd` holds.
- U-Boot can't load a kernel: `bootm`/`fatload` return, `storeboot` fails (old `boot` is zeroed) and `run update` tries the card. With no card in, that ends in the stock recovery, which is still there.
- The kernel starts and panics: U-Boot doesn't get control back and it loops every 10 s. If the root partition never shows up it waits forever. Use the reset key + card.
- Env damaged: put `/root/env.before.bin` back at 628 MiB. Never run `fw_setenv` after a "Bad CRC" warning.
- The card must never hold `aml_sdc_burn.ini`: the reset key would then flash the eMMC.

The MAC, and so the DHCP address, can differ between the reset-key start (U-Boot's default MAC) and a `bootcmd` start (the box's own).

## What was unproven before the install
`fatload mmc 1` reading a FAT partition on the eMMC, and U-Boot accepting an env written by `fw_setenv`. Step 4 tests the second before anything is erased. Both worked.
