# Copy only the files needed to install a board from the deploy directory to
# release/<image> in the build directory. The disk image is decompressed to .img.
#
# GOT_RELEASE_FILES: other deploy files to copy. When it is empty for a machine,
# nothing is released.
# GOT_RELEASE_DEPENDS: tasks that deploy those files.

GOT_RELEASE_DIR ?= "${TOPDIR}/release/${PN}"
GOT_RELEASE_FILES ?= ""
GOT_RELEASE_DEPENDS ?= ""

python do_got_release () {
    import bz2
    import os
    import shutil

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
