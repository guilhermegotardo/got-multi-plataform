# A/B system layout for the Raspberry Pi 3 (see files/wic/got-ab-rpi3.wks).
#
# Each system partition carries its own kernel in /boot, so that an update
# never touches the kernel of the other one. The FAT partition only keeps what
# both share: GPU firmware, device trees, U-Boot, boot.scr and uboot.env.
WKS_FILE:raspberrypi3-64 = "got-ab-rpi3.wks"
RPI_EXTRA_IMAGE_BOOT_FILES:raspberrypi3-64 = "u-boot.bin;${SDIMG_KERNELIMAGE} boot.scr"

# No root= here: boot.scr appends the one of the selected system.
CMDLINE_ROOTFS:raspberrypi3-64 = "${CMDLINE_ROOT_FSTYPE} rootwait"

# Kernel inside the rootfs and fw_printenv/fw_setenv
MACHINE_ESSENTIAL_EXTRA_RDEPENDS:append:raspberrypi3-64 = " \
    kernel-image \
    u-boot-env \
    libubootenv-bin \
"

# Copied with the .img to release/<image> (see classes-recipe/got-release.bbclass)
GOT_RELEASE_FILES:raspberrypi3-64 = " \
    u-boot.bin \
    bcm2710-rpi-3-b.dtb \
    bcm2710-rpi-3-b-plus.dtb \
"
GOT_RELEASE_DEPENDS:raspberrypi3-64 = "virtual/kernel:do_deploy u-boot:do_deploy"

# System A (kernel + rootfs), released as system.img.gz for the TFTP update
GOT_RELEASE_SYSTEM_PART:raspberrypi3-64 = "2"
