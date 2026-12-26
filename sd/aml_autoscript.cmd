# Runs from the box's stock U-Boot (reset key held, or "reboot update").
# No saveenv and no store/mmc write here: the box's eMMC must stay as it is.
setenv bootargs "root=PARTUUID=56454e5a-02 rootfstype=ext4 rootwait rw console=ttyAML0,115200n8 console=tty0 panic=10"
if fatload mmc 0 0x14000000 KERNEL; then if fatload mmc 0 0x1000000 venz.dtb; then bootm 0x14000000 - 0x1000000; fi; fi
