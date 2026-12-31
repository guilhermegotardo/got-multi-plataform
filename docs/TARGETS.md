# Targets

A target is a directory in `layers/meta-got/conf/templates` with the
`local.conf` and `bblayers.conf` used to create its build directory.

| Target | Machine | Hardware |
|---|---|---|
| `qemu` | `qemux86-64` | x86-64 virtual machine |
| `rpi3` | `raspberrypi3-64` | Raspberry Pi 3 Model B and B+ (64-bit) |

Both use the `got` distro (systemd, RPM packages, hostname `got`)
and can build these images, with an OpenSSH server:

| Image | Content |
|---|---|
| `got-image` | base system |

> **Warning:** both targets allow `root` login with an empty password. Use them
> only on a trusted network.

## Build

Run `./init-environment` once (see the [README](../README.md)), then:

```bash
source ./setup-target-env <target>
bitbake got-image           # or got-image-server
```

The build directory is `build/poky-env/build-<target>`, and the images are in
`tmp/deploy/images/<machine>` inside it. The template is only copied when the
build directory is created: later changes to it must also be made in the
`conf/local.conf` of an existing build directory.

## qemu

```bash
source ./setup-target-env qemu
bitbake got-image
runqemu qemux86-64 snapshot nographic
```

With `snapshot`, changes made inside the virtual machine are lost when it stops.

## rpi3

### Release files

At the end of the build, the files needed to install the board are copied to
`release/<image>` in the build directory:

| File | Content |
|---|---|
| `<image>.img` | complete SD card image |
| `u-boot.bin` | U-Boot |
| `bcm2710-rpi-3-b.dtb`, `bcm2710-rpi-3-b-plus.dtb` | device trees |

The directory is recreated on every build: do not keep other files in it. The
list is `GOT_RELEASE_FILES`, in
`layers/meta-got/conf/distro/include/got-ab-rpi3.inc`.

### Serial console

GPIO header pins 8 (TX) and 10 (RX), 3.3 V, 115200 baud. The console uses the
PL011 UART (`ttyAMA0`), so Bluetooth is disabled.

### Write the SD card

This erases the whole card, including `/data`. Replace `sdX` with the card
device (check it with `lsblk`) and unmount its partitions first.

```bash
cd build/poky-env/build-rpi3/release/got-image-server
sudo dd if=got-image-server.img of=/dev/sdX bs=4M conv=fsync status=progress
```

### Partitions

The card has two copies of the system, each with its own kernel:

| Partition | Mounted on | Size | Content |
|---|---|---|---|
| `mmcblk0p1` | `/boot` | 256 MB | GPU firmware, device trees, U-Boot, `boot.scr`, `uboot.env` (shared) |
| `mmcblk0p2` | `/` | 2 GB | system A |
| `mmcblk0p3` | `/` | 2 GB | system B |
| `mmcblk0p4` | `/data` | 512 MB | user data (shared) |

Only the selected system is mounted on `/`. The layout is defined in
`layers/meta-got/files/wic/got-ab-rpi3.wks`.

### Boot

```text
GPU firmware -> U-Boot -> boot.scr -> kernel of the selected system
```

The U-Boot variable `got_part` is the partition to boot: `2` (system A) or `3`
(system B). When it is not set, `boot.scr` sets it to `2` and saves it.

From Linux:

```bash
fw_printenv got_part
fw_setenv got_part 3 && reboot
```

From the U-Boot prompt (press a key during the countdown on the serial console):

```bash
setenv got_part 3; boot            # this boot only
setenv got_part 3; saveenv; boot   # permanent
```

There is no automatic fallback: if the selected system does not boot, select
the other one from the U-Boot prompt.
