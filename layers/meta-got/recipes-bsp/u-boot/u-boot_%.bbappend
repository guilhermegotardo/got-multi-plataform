# got-uboot: U-Boot of the GOT project.
#
# It extends the u-boot recipe instead of being a new one because
# meta-raspberrypi uses u-boot:do_deploy by name to build the SD card image.

FILESEXTRAPATHS:prepend := "${THISDIR}/got-uboot:"

SRC_URI:append:raspberrypi3-64 = " \
    file://got.cfg \
    file://got.env \
"

# Shown in the version: U-Boot 2026.10-got
UBOOT_LOCALVERSION:raspberrypi3-64 = "-got"

# U-Boot looks for the environment file in the board directory
do_configure:prepend:raspberrypi3-64() {
    install -m 0644 ${UNPACKDIR}/got.env ${S}/board/raspberrypi/rpi/got.env
}
