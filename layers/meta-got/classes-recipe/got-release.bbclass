# Copy only the files needed to install a board from the deploy directory to
# release/<image> in the build directory. The disk image is decompressed to .img.
#
# GOT_RELEASE_FILES: other deploy files to copy. When it is empty for a machine,
# nothing is released.
# GOT_RELEASE_DEPENDS: tasks that deploy those files.
# GOT_RELEASE_SYSTEM_PART: number of the partition of the disk image to release
# as system.img.gz, the file that "run got_update" downloads in U-Boot.

GOT_RELEASE_DIR ?= "${TOPDIR}/release/${PN}"
GOT_RELEASE_FILES ?= ""
GOT_RELEASE_DEPENDS ?= ""
GOT_RELEASE_SYSTEM_PART ?= ""

python do_got_release () {
    import bz2
    import gzip
    import os
    import shutil
    import struct

    deploy = d.getVar("DEPLOY_DIR_IMAGE")
    release = d.getVar("GOT_RELEASE_DIR")

    for name in d.getVar("GOT_RELEASE_FILES").split():
        shutil.copyfile(os.path.join(deploy, name), os.path.join(release, name))

    # Skip the blocks of zeros, to keep the image sparse
    source = os.path.join(deploy, d.getVar("IMAGE_LINK_NAME") + ".wic.bz2")
    target = os.path.join(release, d.getVar("PN") + ".img")
    block = 1024 * 1024
    zeros = bytes(block)
    with bz2.open(source) as src, open(target, "wb") as dst:
        while data := src.read(block):
            if data == zeros[:len(data)]:
                dst.seek(len(data), os.SEEK_CUR)
            else:
                dst.write(data)
        dst.truncate()

    part = d.getVar("GOT_RELEASE_SYSTEM_PART")
    if part:
        with open(target, "rb") as src:
            # Partition table in the MBR: start and size in 512-byte sectors
            src.seek(446 + 16 * (int(part) - 1) + 8)
            start, left = (512 * n for n in struct.unpack("<II", src.read(8)))
            if not left:
                bb.fatal("%s has no partition %s" % (target, part))
            src.seek(start)
            with gzip.open(os.path.join(release, "system.img.gz"), "wb", 6) as dst:
                while left:
                    data = src.read(min(block, left))
                    if not data:
                        bb.fatal("%s is truncated" % target)
                    dst.write(data)
                    left -= len(data)

    bb.plain("Release files: %s" % release)
}
do_got_release[cleandirs] = "${GOT_RELEASE_DIR}"
do_got_release[depends] += "${GOT_RELEASE_DEPENDS}"
# Always run, so that the directory exists even when the image was not rebuilt
do_got_release[nostamp] = True
addtask got_release after do_image_complete before do_build

python () {
    if not d.getVar("GOT_RELEASE_FILES").strip():
        bb.build.deltask("do_got_release", d)
}
