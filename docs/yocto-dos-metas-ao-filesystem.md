# Yocto: dos metas até o filesystem

Como o Yocto sai das camadas (`meta-*`) e chega na imagem gravada no SD
card, usando este projeto (GOT, target `rpi3`) como exemplo.

```
 config/got-master.conf.json      ← quais repositórios baixar (bitbake-setup)
            │
 setup-target-env rpi3            ← cria o build dir a partir do template
            │
 build-rpi3/conf/                 ← bblayers.conf + local.conf
            │
 bitbake got-image
   1. parse     lê todas as camadas, monta o "datastore" de variáveis
   2. grafo     resolve dependências entre receitas e tarefas
   3. tarefas   fetch → unpack → patch → configure → compile → install → package
   4. rootfs    instala os pacotes num diretório = filesystem do alvo
   5. imagem    empacota o rootfs (+ boot) num .wic
            │
 tmp/deploy/images/raspberrypi3-64/   ← tudo o que o build gera
            │
 release/got-image/got-image.img      ← vai pro SD card
```

Para uma visão geral do projeto, veja [projeto.md](projeto.md).

---

## 1. Os ingredientes

| Peça | O que é | No GOT |
|---|---|---|
| **BitBake** | O executor. Lê receitas e roda tarefas (parecido com um `make` gigante). Sozinho não sabe nada de Linux. | `build/poky-env/layers/bitbake` |
| **Camada (layer)** | Um diretório `meta-*` com `conf/layer.conf` e receitas. Cada camada cuida de um assunto. | `openembedded-core/meta`, `meta-poky`, `meta-yocto-bsp`, `meta-raspberrypi`, `meta-got` |
| **Receita (`.bb`)** | Como baixar, compilar e instalar **um** software. | `got-app_1.0.bb`, `got-image.bb` |
| **Append (`.bbappend`)** | Altera uma receita de outra camada sem copiá-la. | `rpi-u-boot-scr.bbappend` (troca o script de boot) |
| **Classe (`.bbclass`)** | Lógica reaproveitável, usada com `inherit`. | `inherit systemd`, `inherit core-image`, `got-release` (nossa) |
| **Conf (`.conf`)** | Variáveis globais: máquina, distro, camada, build local. | `got.conf`, `local.conf`, `layer.conf` |
| **Fragmento** | Um `.conf` pequeno que você liga ou desliga por nome (`OE_FRAGMENTS`). | `meta-got/yocto/root-login-with-empty-password` |

### Quem faz o quê entre as camadas

- **openembedded-core (`meta`)**: o núcleo. Tem as receitas de base (glibc,
  busybox, systemd, gcc…), as classes principais (`core-image`,
  `kernel`, `systemd`…) e as máquinas `qemu*`.
- **meta-poky**: a distro de referência `poky` (políticas padrão).
- **meta-yocto-bsp**: BSPs de referência (placas genéricas).
- **meta-raspberrypi**: o **BSP** do Pi. Define a máquina `raspberrypi3-64`,
  o kernel do Pi, o firmware da GPU (`bootfiles`), o `config.txt`, o U-Boot
  do Pi e um layout padrão do `.wic`, que trocamos pelo nosso. As variáveis `ENABLE_UART`,
  `RPI_EXTRA_CONFIG` e `RPI_USE_U_BOOT` vêm daqui.
- **meta-got**: a nossa camada. A distro `got`, as imagens `got-image` e
  `got-image-server`, o `got-app`, o layout A/B do cartão, o script de boot
  e os templates de build.

A ideia central: **máquina** (hardware, vem do BSP), **distro** (políticas,
`got.conf`) e **imagem** (o que vai dentro, `got-image.bb`) são três eixos
independentes. Dá para trocar a máquina de `qemux86-64` para
`raspberrypi3-64` sem tocar na distro nem na imagem.

---

## 2. Montando o ambiente

1. **`bitbake-setup`** lê [config/got-master.conf.json](../config/got-master.conf.json)
   e clona `bitbake`, `openembedded-core`, `meta-yocto` e `meta-raspberrypi`
   em `build/poky-env/layers/`. A `meta-got` não é clonada: ela é usada
   direto deste repositório (`bb-layers-file-relative`).
2. **`source ./setup-target-env rpi3`** define
   `TEMPLATECONF=layers/meta-got/conf/templates/rpi3` e chama o
   `oe-init-build-env`. Na primeira vez, ele copia os templates para:
   - `build/poky-env/build-rpi3/conf/bblayers.conf`: **quais camadas**
     entram no build.
   - `build/poky-env/build-rpi3/conf/local.conf`: **qual máquina, qual
     distro** e os ajustes locais.

   ⚠️ A cópia só acontece se o `conf/` ainda não existe. Se você mudar o
   `local.conf.sample` depois, o build dir antigo **não** pega a mudança:
   edite o `conf/local.conf` dele ou apague o `conf/` e rode o
   `setup-target-env` de novo.

---

## 3. Parse: o BitBake lê tudo

Ao rodar `bitbake got-image`, a ordem é:

1. **`bblayers.conf`**: lista das camadas.
2. **`layer.conf` de cada camada**: diz o nome (`LAYERNAME`) e as
   dependências (`LAYERDEPENDS`). O BitBake encontra as receitas sozinho e
   ordena as camadas pelas dependências; neste formato não se define
   `BBFILES` nem prioridade em número. A nossa depende de `oe-core` e
   `meta-yocto-poky`, por isso fica à frente delas e consegue sobrescrever
   arquivos.
3. **`bitbake.conf`** (do oe-core), que inclui, nesta ordem:
   - `local.conf` → define `MACHINE = "raspberrypi3-64"` e `DISTRO = "got"`
   - `conf/machine/raspberrypi3-64.conf` (meta-raspberrypi) → arquitetura
     (aarch64, cortex-a53), kernel, device trees e, via `rpi-base.inc`,
     `IMAGE_FSTYPES = "tar.bz2 ext3 wic.bz2 wic.bmap"`…
   - `conf/distro/got.conf` (meta-got) → `require poky.conf`, systemd como
     init, RPM como formato de pacote, hostname `got` e o layout A/B
     (`got-ab-rpi3.inc`, que só vale para a `raspberrypi3-64`).
   - os fragmentos de `OE_FRAGMENTS`.
4. **Todas as receitas** (`.bb` + `.bbappend` + classes herdadas). Cada
   uma vira um conjunto de variáveis e tarefas.

O resultado é um grande dicionário de variáveis por receita. Para ver
o valor final de qualquer variável, e de onde ela veio:

```bash
bitbake-getvar -r got-image IMAGE_INSTALL
bitbake -e got-image | less        # tudo, com o histórico de cada atribuição
```

Operadores que você vai ver: `=` (atribui), `?=` (só se não definido),
`??=` (padrão fraco), `+=` / `:append` (adiciona), `:qemuall` /
`:raspberrypi3-64` (vale só para aquela máquina, os chamados *overrides*).

---

## 4. Grafo de dependências

O BitBake parte de `got-image` e puxa tudo de que ele precisa:

- `IMAGE_INSTALL` (pacotes que vão **para o alvo**) → `packagegroup-core-boot`,
  `got-app`, `openssh`…
- `DEPENDS` de cada receita (precisa existir **na hora de compilar**) → por
  exemplo, o compilador cruzado, bibliotecas e headers.
- `RDEPENDS` (precisa estar **no alvo em tempo de execução**).

Cada receita gera várias **tarefas** (`do_fetch`, `do_compile`…) e o grafo é
entre tarefas, não entre receitas. Por isso o BitBake roda muitas em
paralelo.

Antes de executar uma tarefa, ele calcula um **hash** de tudo que a
influencia (variáveis, arquivos, hashes das dependências). Se já existe
resultado com esse hash no **sstate-cache** (local ou no mirror da CDN,
fragmento `sstate-mirror-cdn`), ele reaproveita e pula a compilação. É
por isso que o segundo build é tão mais rápido.

Ferramentas úteis:

```bash
bitbake -g got-image                 # gera task-depends.dot
bitbake-layers show-layers           # camadas em uso
bitbake-layers show-recipes got-app  # de qual camada vem a receita
bitbake-layers show-appends          # quem faz bbappend em quem
```

---

## 5. Vida de uma receita: `got-app`

Tudo acontece em `tmp/work/<arquitetura>/<receita>/<versão>/`. Para o
got-app: `tmp/work/cortexa53-nocrypto-poky-linux/got-app/1.0/`.

| Tarefa | O que faz | Onde fica o resultado |
|---|---|---|
| `do_fetch` | Baixa o que está em `SRC_URI` (git, tarball, `file://`). | `downloads/` |
| `do_unpack` | Extrai e copia para o diretório de trabalho. | `sources/` (`S`, `UNPACKDIR`) |
| `do_patch` | Aplica os `.patch` do `SRC_URI`. | |
| `do_prepare_recipe_sysroot` | Monta um sysroot só com o que está no `DEPENDS`. | `recipe-sysroot/`, `recipe-sysroot-native/` |
| `do_configure` | `./configure`, `cmake`, `meson`… (no got-app não faz nada). | |
| `do_compile` | Compila com o compilador **cruzado** (`${CC}` = `aarch64-poky-linux-gcc …`). | `${B}` |
| `do_install` | Instala num **rootfs falso**, `${D}`. Aqui o got-app põe `/usr/bin/got-app` e o `.service`. | `image/` |
| `do_package` | Divide `${D}` em pacotes (`got-app`, `got-app-dbg`, `-dev`…), faz strip, analisa dependências de bibliotecas. | `packages-split/` |
| `do_package_write_rpm` | Gera os `.rpm` (porque a distro tem `PACKAGE_CLASSES = "package_rpm"`). | `tmp/deploy/rpm/cortexa53_nocrypto/` |
| `do_populate_sysroot` | Exporta headers e libs para outras receitas compilarem contra esta. | `sysroot-destdir/` |

Logs e os scripts exatos de cada tarefa ficam em `temp/`
(`log.do_compile`, `run.do_compile`…). Quando algo falha, é lá que se olha.

O `inherit systemd` adiciona a lógica de habilitar o `got-app.service` no
boot (`SYSTEMD_AUTO_ENABLE = "enable"`).

Detalhe: o got-app é compilado para `cortexa53-nocrypto` (arquitetura do
pacote, reaproveitável por qualquer placa com esse núcleo), enquanto
kernel, bootloader e a imagem são específicos da máquina e ficam em
`raspberrypi3_64-poky-linux/`.

---

## 6. Do pacote ao filesystem: a imagem

`got-image.bb` não compila nada. Ela herda `core-image` e só declara **o que
instalar**. Suas tarefas ficam em
`tmp/work/raspberrypi3_64-poky-linux/got-image/1.0/`:

1. **`do_rootfs`**
   - Cria um repositório com todos os `.rpm` necessários
     (`oe-rootfs-repo/`).
   - Usa o **dnf** (gerenciador de pacotes do RPM) para instalar
     `IMAGE_INSTALL` e suas dependências num diretório vazio: **`rootfs/`**.
     Esse diretório **é** o filesystem do Pi (`/bin`, `/etc`, `/usr`…).
   - Roda os *postinst* dos pacotes (habilitar serviços do systemd, criar
     usuários…).
   - Aplica as `IMAGE_FEATURES` / `EXTRA_IMAGE_FEATURES`: `ssh-server-openssh`
     e, pelo fragmento, `empty-root-password` e `allow-root-login`.
   - Tudo roda sob o **pseudo**, um "fakeroot" que finge ser root para que
     os arquivos fiquem com dono `root` e as permissões certas, sem você
     ser root de verdade.
   - Gera o manifesto (lista do que entrou) em
     `tmp/deploy/images/raspberrypi3-64/*.manifest`.

2. **`do_image_*`**: transforma o diretório `rootfs/` em arquivos de
   imagem, conforme `IMAGE_FSTYPES`:
   - `tar.bz2` / `ext3`: o rootfs como tarball ou como partição solta
     (no QEMU, o `got-image.bb` acrescenta `ext4`, que é o que o runqemu usa).
   - `wic`: um **disco inteiro** com tabela de partições. O layout vem do
     nosso `files/wic/got-ab-rpi3.wks`, que substitui o do meta-raspberrypi:

     ```
     ┌──────────────────────────┬──────────────┬──────────────┬─────────────┐
     │ p1: boot (FAT, 256 MB)   │ p2: sistema A│ p3: sistema B│ p4: /data   │
     │  bootcode.bin, start*.elf│ (ext4, 2 GB) │ (ext4, 2 GB) │ (ext4,      │
     │  fixup*.dat (GPU)        │  conteúdo de │  igual ao A  │  512 MB)    │
     │  config.txt, cmdline.txt │  rootfs/, com│  ao sair do  │  vazia      │
     │  kernel8.img (= U-Boot)  │  o kernel em │  build       │             │
     │  boot.scr, *.dtb,        │  /boot/Image │              │             │
     │  overlays/               │              │              │             │
     └──────────────────────────┴──────────────┴──────────────┴─────────────┘
     ```
     Os detalhes estão em [particionamento-ab.md](particionamento-ab.md).

     A partição de boot é preenchida com o que outras receitas colocaram em
     `tmp/deploy/images/raspberrypi3-64/` (`bootfiles/`, dtbs, U-Boot
     e `boot.scr`). O kernel vai dentro de cada sistema. Os temporários do
     wic ficam em `build-wic/` e `tmp-wic/`.
   - `wic.bz2`: o `.wic` comprimido. `wic.bmap`: mapa de blocos usados
     (para o `bmaptool` pular espaço vazio).

3. **`do_image_complete`**: copia tudo para
   **`tmp/deploy/images/raspberrypi3-64/`** e cria os links sem data
   (`got-image-raspberrypi3-64.rootfs.wic.bz2`).

4. **`do_got_release`** (nossa, só no `rpi3`): copia para
   **`release/got-image/`**, no diretório de build, só o necessário para
   instalar a placa: o `.img` já descompactado, o U-Boot e os device trees
   do Pi 3 B e B+.

---

## 7. E no Pi, como sobe?

```
GPU (ROM) → bootcode.bin → start.elf lê config.txt
         → carrega kernel8.img (que é o U-Boot, por causa de RPI_USE_U_BOOT)
U-Boot   → roda boot.scr → lê got_part (2 = sistema A, 3 = sistema B)
         → carrega /boot/Image dessa partição → booti (com o .dtb do firmware)
Kernel   → monta a mesma partição como /  (root= acrescentado pelo boot.scr)
systemd  → sobe os serviços, incluindo got-app.service e sshd
Console  → ttyAMA0 a 115200 nos pinos 8/10 (ENABLE_UART + disable-bt)
```

A escolha do sistema está explicada em [uboot-ab.md](uboot-ab.md).

---

## 8. Resumo de onde mexer

| Quero… | Mexo em |
|---|---|
| Trocar a placa | `MACHINE` no `local.conf` (ou o template) |
| Adicionar um programa em todas as imagens | `IMAGE_INSTALL:append` no `got-image.bb` |
| Adicionar um programa só no servidor | `IMAGE_INSTALL:append` no `got-image-server.bb` |
| Criar meu próprio programa | nova receita em `meta-got/recipes-*/` |
| Mudar uma receita de outra camada | `.bbappend` na `meta-got` |
| Política global (init, formato de pacote, features) | `conf/distro/got.conf` |
| Ajuste só da minha máquina de build | `build-*/conf/local.conf` |
| `config.txt` / UART do Pi | variáveis `RPI_*` e `ENABLE_UART` (meta-raspberrypi) |
| Partições do cartão | `files/wic/got-ab-rpi3.wks` |
| Script de boot | `boot.cmd.in`, em `dynamic-recipes/meta-raspberrypi` |
| Arquivos da pasta `release` | `GOT_RELEASE_FILES` no `got-ab-rpi3.inc` |

## 9. Comandos do dia a dia

```bash
source ./setup-target-env rpi3
bitbake got-image                       # build completo
bitbake got-app -c compile -f           # forçar só uma tarefa
bitbake got-app -c cleansstate          # recomeçar a receita do zero
bitbake got-app -c devshell             # shell com o ambiente cruzado
bitbake-getvar -r got-image IMAGE_FSTYPES
oe-pkgdata-util list-pkg-files got-app  # o que cada pacote instala
```
