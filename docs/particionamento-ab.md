# Particionamento A/B: da configuração no Yocto ao build

Como o target `rpi3` chega a um cartão SD com dois sistemas e uma partição de
dados. A escolha de qual sistema iniciar fica no U-Boot e está explicada em
[uboot-ab.md](uboot-ab.md). Para gravar o cartão e trocar de sistema, veja
[TARGETS.md](TARGETS.md).

## 1. O resultado

| Partição | Tipo | Tamanho | Conteúdo |
|---|---|---|---|
| `mmcblk0p1` | FAT | 256 MB | firmware da GPU, device trees, U-Boot, `boot.scr`, `uboot.env` |
| `mmcblk0p2` | ext4 | 2 GB | sistema A, com o próprio kernel |
| `mmcblk0p3` | ext4 | 2 GB | sistema B, com o próprio kernel |
| `mmcblk0p4` | ext4 | 512 MB | `/data`, compartilhada pelos dois sistemas |

Cada sistema tem o seu kernel para que atualizar um não mexa no outro. O que
está em `p1` e `p4` é compartilhado.

## 2. O caminho completo

```
 conf/templates/rpi3/local.conf.sample   MACHINE = raspberrypi3-64, DISTRO = got
            │
 conf/distro/got.conf                require got-ab-rpi3.inc
            │
 conf/distro/include/got-ab-rpi3.inc define o .wks, os arquivos de boot e os pacotes
            │
 bitbake got-image
   1. do_rootfs       instala os pacotes (com o kernel) em um diretório
   2. do_image_wic    o wic lê o .wks e monta as 4 partições
            │
 got-image-raspberrypi3-64.rootfs.wic.bz2   ← vai para o cartão
```

Os caminhos desta seção são relativos a `layers/meta-got`.

## 3. A configuração: `got-ab-rpi3.inc`

O `got.conf` inclui este arquivo para qualquer target, mas todas as variáveis
terminam em `:raspberrypi3-64`. Esse sufixo (override) faz com que só valham
quando `MACHINE` é `raspberrypi3-64`. O target `qemu` não é afetado.

### Qual desenho de partições usar

```bitbake
WKS_FILE:raspberrypi3-64 = "got-ab-rpi3.wks"
```

Troca o `sdimage-raspberrypi.wks` do `meta-raspberrypi`, que só tem `/boot` e
`/`. O BitBake procura o arquivo na pasta `files/wic` de cada camada.

### O que vai para a partição de boot

```bitbake
RPI_EXTRA_IMAGE_BOOT_FILES:raspberrypi3-64 = "u-boot.bin;${SDIMG_KERNELIMAGE} boot.scr"
```

- `u-boot.bin;kernel8.img` copia o `u-boot.bin` com o nome `kernel8.img`. É esse
  nome que o firmware do Pi procura, então ele carrega o U-Boot como se fosse o
  kernel.
- `boot.scr` é o script que o U-Boot executa.
- O valor padrão também copiava o kernel (`Image`) para cá. Ele saiu porque
  agora fica dentro de cada sistema.

O `meta-raspberrypi` acrescenta sozinho o firmware da GPU e os device trees.

### A linha de comando do kernel, sem `root=`

```bitbake
CMDLINE_ROOTFS:raspberrypi3-64 = "${CMDLINE_ROOT_FSTYPE} rootwait"
```

O padrão gravaria um `root=` fixo no `cmdline.txt`. Como a partição raiz depende
do sistema escolhido, quem acrescenta o `root=` é o `boot.scr`.

### Os pacotes dentro do sistema

```bitbake
MACHINE_ESSENTIAL_EXTRA_RDEPENDS:append:raspberrypi3-64 = " \
    kernel-image \
    u-boot-env \
    libubootenv-bin \
"
```

| Pacote | Para que serve |
|---|---|
| `kernel-image` | coloca o kernel em `/boot` dentro do sistema |
| `libubootenv-bin` | comandos `fw_printenv` e `fw_setenv` |
| `u-boot-env` | `/etc/fw_env.config`, que diz a esses comandos onde está o `uboot.env` |

## 4. O desenho: `got-ab-rpi3.wks`

O arquivo fica em `files/wic` e cada linha `part` cria uma partição, na ordem em
que aparece:

```
part /boot --source bootimg-partition --ondisk mmcblk0 --fstype=vfat --label boot --active --align 4096 --fixed-size 256
part / --source rootfs --ondisk mmcblk0 --fstype=ext4 --label system-a --align 4096 --fixed-size 2048
part --source rootfs --ondisk mmcblk0 --fstype=ext4 --label system-b --align 4096 --fixed-size 2048
part /data --ondisk mmcblk0 --fstype=ext4 --label data --align 4096 --fixed-size 512 --fsoptions "defaults,nofail"
```

| Opção | Significado |
|---|---|
| `/boot`, `/`, `/data` | ponto de montagem. A `system-b` não tem nenhum |
| `--source bootimg-partition` | preenche com os arquivos de boot da seção 3 |
| `--source rootfs` | preenche com o sistema gerado pelo `do_rootfs` |
| sem `--source` | cria a partição vazia |
| `--ondisk mmcblk0` | nome do disco no Pi, usado para gerar o `/etc/fstab` |
| `--active` | marca a partição como inicializável |
| `--align 4096` | alinha o início da partição em múltiplos de 4096 KiB (4 MiB) |
| `--fixed-size` | tamanho exato, em MB. Se o conteúdo não couber, o build falha |
| `--fsoptions` | opções de montagem. Com `nofail`, o boot continua mesmo sem a `/data` |

As duas linhas com `--source rootfs` usam a mesma origem. Por isso A e B saem do
build com o mesmo conteúdo.

A ordem importa: o `boot.scr` conta com o sistema A na partição 2 e o B na 3.

## 5. O build

### `do_rootfs`

Instala os pacotes em um diretório. Por causa do `kernel-image`, ele contém:

```
/boot/Image -> Image-<versão>
/boot/Image-<versão>
```

### `do_image_wic`

Chama o `wic`, que:

1. acrescenta ao `/etc/fstab` as partições com ponto de montagem, menos a `/`:

   ```
   /dev/mmcblk0p1  /boot  vfat  defaults         0  0
   /dev/mmcblk0p4  /data  ext4  defaults,nofail  0  0
   ```

   A raiz fica de fora, e é isso que permite usar o mesmo `fstab` em A e em B.
2. cria um arquivo para cada partição;
3. junta tudo em um único `.wic`, com a tabela de partições no início.

Depois a imagem é compactada em `.wic.bz2`, e um `.wic.bmap` indica quais blocos
têm dados.

### Onde ficam os arquivos

A partir de `build/poky-env/build-rpi3/tmp`:

| Caminho | Conteúdo |
|---|---|
| `deploy/images/raspberrypi3-64/` | imagem final, `boot.scr`, `u-boot.bin` |
| `work/raspberrypi3_64-poky-linux/got-image/1.0/rootfs/` | sistema antes de virar partição |
| `work/raspberrypi3_64-poky-linux/got-image/1.0/build-wic/` | cada partição em separado (`*.direct.p1` a `*.direct.p4`) |

## 6. Conferir o resultado

A tabela de partições, sem descompactar a imagem inteira:

```bash
cd build/poky-env/build-rpi3/tmp/deploy/images/raspberrypi3-64
bzcat got-image-raspberrypi3-64.rootfs.wic.bz2 | head -c 1M > /tmp/got-tabela.img
/usr/sbin/fdisk -l /tmp/got-tabela.img
```

O kernel dentro do sistema B, a partir da raiz do projeto:

```bash
cd build/poky-env/build-rpi3/tmp/work/raspberrypi3_64-poky-linux/got-image/1.0/build-wic
/usr/sbin/debugfs -R 'ls -l /boot' *.direct.p3
```

No Pi:

```bash
lsblk
cat /proc/cmdline     # root= mostra o sistema em uso
```

## 7. Cuidados

- **O `/boot` do Pi ligado não mostra o kernel do sistema.** A partição FAT é
  montada por cima da pasta `/boot`. O kernel continua lá, escondido, e o U-Boot
  o lê direto do ext4.
- **Os device trees são compartilhados.** Eles ficam em `p1`, e não junto de cada
  kernel. Um kernel novo que exija um device tree novo também exige atualizar
  `p1`, o que afeta os dois sistemas.
- **`/etc`, `/home` e `/var` pertencem a cada sistema.** Só o que está em `/data`
  aparece nos dois.
- **Gravar a imagem inteira apaga tudo**, inclusive a `/data`.

## 8. Onde mexer

| Para mudar | Edite |
|---|---|
| tamanho das partições | `--fixed-size` no `got-ab-rpi3.wks` |
| arquivos da partição de boot | `RPI_EXTRA_IMAGE_BOOT_FILES` no `got-ab-rpi3.inc` |
| ordem ou número das partições | `got-ab-rpi3.wks` e também o `boot.cmd.in` |

Depois rode `bitbake got-image`. O BitBake percebe a mudança no `.wks` e monta a
imagem de novo. Uma mudança de tamanho só chega ao Pi regravando o cartão.
