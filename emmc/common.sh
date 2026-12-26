# Sourced by install and set-boot. Finds the eMMC and refuses anything that isn't this box's.
MIB=1048576; SIZE=7818182656; EMMC_ID=56454e5b; CARD_ID=56454e5a; ENV_OFF=$((628*MIB)); ENVMD5=1099623b1b2644ef56591305a1ebe194; P2=1356; BLMD5=245028f3d3fba532c7fb3cd777af2399
die(){ echo "STOP: $*" >&2; exit 1; }
find_emmc(){
  local b n; D=
  for b in /sys/block/mmcblk*; do n=${b##*/}; case $n in *boot*|*rpmb*) continue;; esac
    if [ "$(cat "$b/device/type")" = MMC ] && [ "$(blockdev --getsize64 "/dev/$n")" = $SIZE ]; then D=/dev/$n; fi; done
  [ -n "$D" ] || die "eMMC not found"
  [ "$(dd if="$D" bs=1 skip=$((36*MIB)) count=3 status=none)" = MPT ] || die "vendor table not at 36 MiB"
  [ "$(dd if="$D" bs=512 skip=1 count=8191 status=none | md5sum | cut -c1-32)" = "$BLMD5" ] || die "bootloader differs from the backup"
}
