SUMMARY = "Got Project Linux image"
DESCRIPTION = "Image for Got project"
LICENSE = "MIT"

inherit core-image got-release

IMAGE_INSTALL:append = " got-app"

# runqemu cannot boot .zst images in read-write mode: also build a raw ext4
# for QEMU machines and make it the default image runqemu boots.
IMAGE_FSTYPES:append:qemuall = " ext4"
QB_DEFAULT_FSTYPE:qemuall = "ext4"
