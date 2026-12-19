SUMMARY = "Test application from Got Target"
DESCRIPTION = "C App that runs cyclic as systemd service"

LICENSE = "LicenseRef-got-app-CLOSED"
NO_GENERIC_LICENSE[got-app-CLOSED] = "LICENSE"
LIC_FILES_CHKSUM = "file://LICENSE;md5=d078d3f731b265726308a526ac27700d"

SRC_URI = " \
    file://got-app.c \
    file://got-app.service \
    file://LICENSE \
"

S = "${UNPACKDIR}"

inherit systemd

SYSTEMD_SERVICE:${PN} = "got-app.service"
SYSTEMD_AUTO_ENABLE = "enable"

do_compile() {
    ${CC} ${CFLAGS} ${LDFLAGS} ${S}/got-app.c -o ${B}/got-app
}

do_install() {
    install -d ${D}${bindir}
    install -m 0755 ${B}/got-app ${D}${bindir}/got-app

    install -d ${D}${systemd_system_unitdir}
    install -m 0644 ${S}/got-app.service \
        ${D}${systemd_system_unitdir}/got-app.service
}