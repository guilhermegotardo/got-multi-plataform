# GOT Multi Plataform: visão geral do projeto

O projeto gera um sistema Linux próprio, a distro **Gothardt** (`got`), com o
Yocto. A mesma base atende placas diferentes. Hoje há dois targets:

| Target | Para que serve |
|---|---|
| `rpi3` | Raspberry Pi 3 Model B e B+, o hardware do servidor caseiro |
| `qemu` | máquina virtual x86-64, para testar no PC sem uma placa |

Este documento mostra o projeto inteiro e, na [seção 10](#10-o-que-faz-cada-arquivo),
o que faz cada arquivo. Alguns assuntos têm um documento próprio:

| Documento | Assunto |
|---|---|
| [TARGETS.md](TARGETS.md) | compilar, gravar o cartão e usar cada target |
| [particionamento-ab.md](particionamento-ab.md) | partições do cartão, da configuração ao build |
| [uboot-ab.md](uboot-ab.md) | como o U-Boot escolhe o sistema A ou B e como recuperar um sistema por TFTP |
| [yocto-dos-metas-ao-filesystem.md](yocto-dos-metas-ao-filesystem.md) | conceitos do Yocto, com este projeto de exemplo |

> **Atenção:** nos dois targets, o `root` entra sem senha, inclusive por SSH.
> Use só em uma rede confiável.

## 1. Começar

É preciso ter Git, Python 3 e os
[pacotes que o Yocto exige](https://docs.yoctoproject.org/ref-manual/system-requirements.html).

```bash
./init-environment                 # só na primeira vez
source ./setup-target-env rpi3     # em cada terminal novo
bitbake got-image-server
```

A imagem sai em `build/poky-env/build-rpi3/release/got-image-server`. O
[TARGETS.md](TARGETS.md) explica como gravá-la no cartão.

O primeiro build é demorado e ocupa dezenas de GB. Os seguintes reaproveitam o
que não mudou.

## 2. Do repositório à placa

```mermaid
flowchart TD
    A["config/got-master.conf.json<br/>versões das camadas"] --> B["./init-environment<br/>baixa as camadas"]
    B --> C["source ./setup-target-env rpi3<br/>cria o diretório de build"]
    T["conf/templates/rpi3<br/>local.conf e bblayers.conf"] --> C
    C --> D["bitbake got-image-server"]
    L["layers/meta-got<br/>distro, imagens, receitas"] --> D
    D --> E["tmp/deploy/images<br/>tudo o que o Yocto gera"]
    E --> F["release/got-image-server<br/>.img, system.img.gz,<br/>U-Boot e device trees"]
    F -->|".img: primeira gravação"| G["cartão SD"]
    G --> H["Raspberry Pi 3"]
    F -->|"system.img.gz: recuperação<br/>por TFTP"| H
```

## 3. Estrutura do repositório

```text
got-multi-plataform/
├── init-environment          instala o ambiente
├── setup-target-env          ativa um target
├── setup-qemu-env            atalho para o target qemu
├── config/
│   └── got-master.conf.json  repositórios e versões das camadas
├── docs/
├── layers/meta-got/          a camada do projeto
│   ├── classes-recipe/       got-release: copia os arquivos de instalação
│   ├── conf/
│   │   ├── layer.conf        nome e dependências da camada
│   │   ├── distro/           a distro got e o layout A/B do Pi 3
│   │   ├── fragments/        login do root sem senha
│   │   └── templates/        um diretório por target
│   ├── dynamic-recipes/      só vale quando a meta-raspberrypi está no build
│   ├── files/wic/            partições do cartão
│   ├── recipes-apps/         got-app
│   ├── recipes-bsp/u-boot/   got-uboot: o U-Boot do projeto
│   └── recipes-core/images/  got-image e got-image-server
├── bitbake/                  baixado pelo init-environment, fora do git
└── build/                    camadas e builds, fora do git
```

Dentro de `build/poky-env`:

| Caminho | Conteúdo |
|---|---|
| `layers/` | camadas baixadas, nas versões fixadas |
| `build-<target>/conf/` | configuração do target, copiada do template |
| `build-<target>/downloads/` | código-fonte baixado |
| `build-<target>/sstate-cache/` | cache do que já foi compilado |
| `build-<target>/tmp/` | trabalho e saída do Yocto |
| `build-<target>/release/` | arquivos para instalar na placa (só no `rpi3`) |

## 4. Camadas

Cada camada cuida de um assunto. A `meta-got` guarda tudo o que é do projeto;
as outras são usadas sem alteração.

```mermaid
flowchart BT
    core["openembedded-core<br/>receitas e classes básicas"]
    poky["meta-poky<br/>distro de referência"]
    bsp["meta-yocto-bsp<br/>placas de referência"]
    rpi["meta-raspberrypi<br/>kernel, firmware e U-Boot do Pi"]
    got["meta-got<br/>este projeto"]
    poky --> core
    rpi --> core
    got --> core
    got --> poky
    got -.->|"só no target rpi3"| rpi
```

As setas indicam as dependências declaradas; a `meta-yocto-bsp` não declara
nenhuma. A ligação com a `meta-raspberrypi` é
opcional: as receitas em `dynamic-recipes/meta-raspberrypi` só são lidas quando
ela está no build. Por isso o target `qemu` funciona sem ela.

O `LAYERDEPENDS` do `layer.conf` põe a `meta-got` à frente da `meta-poky`. Neste
formato de camada não se define prioridade em número (`BBFILE_PRIORITY`).

### Versões

O `config/got-master.conf.json` fixa o commit de cada repositório. As camadas
são da versão de desenvolvimento do Yocto (`garburn`), e não de uma versão
estável.

Uma exceção: a pasta `bitbake/` da raiz segue o branch `master`. Ela só fornece
o `bitbake-setup`, que instala o ambiente. O BitBake que compila é o de
`build/poky-env/layers`, com a versão fixada.

## 5. Preparar o ambiente

O `init-environment` faz a instalação e o `setup-target-env` ativa um target:

```mermaid
flowchart TD
    I["./init-environment"] --> F{"com -f?"}
    F -->|sim| R["apaga bitbake/ e build/"]
    F -->|não| K{"bitbake/ existe?"}
    R --> K
    K -->|não| N["clona o BitBake"]
    K -->|sim| S["bitbake-setup baixa as camadas"]
    N --> S
    S --> AA["configura o AppArmor, com sudo"]
    AA --> T["source ./setup-target-env target"]
    T --> X{"build-target já tem conf/?"}
    X -->|não| Y["copia o template do target"]
    X -->|sim| Z["mantém a configuração atual"]
    Y --> P["pronto para o bitbake"]
    Z --> P
```

- **O `-f` apaga a pasta `build/` inteira**, com os builds, os downloads, o cache
  e qualquer arquivo seu que esteja nela.
- **O template só é copiado na primeira vez.** Mudanças posteriores nele precisam
  ser repetidas no `conf/local.conf` do diretório de build existente.
- Sem argumento, o `setup-target-env` usa o `qemu`.
- O perfil do AppArmor permite que o BitBake use *user namespaces*, que o Ubuntu
  bloqueia por padrão.

## 6. Como a configuração se combina

Três escolhas independentes definem o que é gerado: a **máquina** (o hardware),
a **distro** (as regras do sistema) e a **imagem** (os programas).

```mermaid
flowchart LR
    LC["local.conf do target"] --> M["MACHINE<br/>raspberrypi3-64 ou qemux86-64"]
    LC --> DI["DISTRO<br/>got"]
    LC --> FR["fragmentos<br/>root sem senha, cache da CDN"]
    CMD["comando bitbake"] --> IM["imagem<br/>got-image ou got-image-server"]
    M --> OUT["sistema final"]
    DI --> OUT
    FR --> OUT
    IM --> OUT
```

### Distro: `got.conf`

Parte da distro `poky` e muda o seguinte:

| Item | Valor |
|---|---|
| nome e versão | Gothardt 1.0 |
| init | systemd |
| pacotes | RPM |
| hostname | `got` |
| layout A/B | `got-ab-rpi3.inc`, que só vale para a `raspberrypi3-64` |

### Targets: `conf/templates`

| Configuração | `qemu` | `rpi3` |
|---|---|---|
| `MACHINE` | `qemux86-64` | `raspberrypi3-64` |
| servidor SSH (OpenSSH) | sim | sim |
| root sem senha | sim | sim |
| cache público do Yocto (CDN) | sim | sim |
| camada `meta-raspberrypi` | não | sim |
| serial nos pinos 8 e 10 | não se aplica | `ENABLE_UART` |
| Bluetooth | não se aplica | desligado, para a serial usar a UART estável |
| U-Boot | não | `RPI_USE_U_BOOT` |

O template `default` não define máquina nem distro. Ele não é um target pronto.

### Imagens: `recipes-core/images`

| Imagem | Conteúdo |
|---|---|
| `got-image` | sistema básico e o `got-app` |
| `got-image-server` | igual à `got-image` por enquanto; os pacotes do servidor entram aqui |

A `got-image-server` inclui a `got-image` com `require`, então o que entrar na
primeira vale para as duas.

### Aplicação: `got-app`

É um programa de teste em C. O systemd o inicia no boot e o reinicia se ele
parar. A cada 10 segundos ele escreve a hora no log:

```bash
systemctl status got-app
journalctl -u got-app -f
```

A receita serve de modelo para outros programas do projeto.

## 7. O que acontece no build

```mermaid
flowchart TD
    P["lê as camadas e as receitas"] --> H{"resultado no cache?"}
    H -->|sim| RPM["pacotes RPM"]
    H -->|não| CO["baixa, compila e empacota"]
    CO --> RPM
    RPM --> RF["do_rootfs<br/>instala os pacotes em um diretório"]
    RF --> W["do_image_wic<br/>monta as 4 partições"]
    BF["firmware, U-Boot, boot.scr<br/>e device trees"] --> W
    W --> IC["do_image_complete<br/>copia para tmp/deploy/images"]
    IC --> GR["do_got_release<br/>copia para release/"]
```

O diagrama mostra o `rpi3`. No `qemu` não há `do_got_release`, e a saída usada é
um `ext4`, que o `runqemu` abre direto da `deploy`.

### A pasta `release`

A `deploy` tem centenas de arquivos. A classe `got-release` separa os
necessários para instalar a placa:

| Arquivo | Conteúdo |
|---|---|
| `<imagem>.img` | cartão completo, já descompactado |
| `system.img.gz` | um sistema só (kernel e rootfs), para a recuperação por TFTP |
| `u-boot.bin` | U-Boot |
| `bcm2710-rpi-3-b.dtb` | device tree do Pi 3 B |
| `bcm2710-rpi-3-b-plus.dtb` | device tree do Pi 3 B+ |

Para gravar o cartão basta o `.img`, que já contém os outros. Ele tem cerca de 4,75 GB
porque é a cópia do cartão inteiro, com o espaço vazio das partições. A pasta é
refeita a cada build, então não guarde nada nela.

A lista fica em `GOT_RELEASE_FILES`, no `got-ab-rpi3.inc`. Uma máquina sem essa
variável não gera a pasta.

## 8. O cartão do Raspberry Pi

São dois sistemas completos, cada um com o próprio kernel, e uma partição de
dados comum:

```mermaid
flowchart LR
    subgraph SD["cartão SD"]
        direction LR
        P1["p1: /boot<br/>FAT, 256 MB<br/>firmware, U-Boot,<br/>boot.scr, uboot.env"]
        P2["p2: sistema A<br/>ext4, 2 GB"]
        P3["p3: sistema B<br/>ext4, 2 GB"]
        P4["p4: /data<br/>ext4, 512 MB"]
    end
    P1 -->|"got_part=2"| P2
    P1 -->|"got_part=3"| P3
    P2 -.->|"monta"| P4
    P3 -.->|"monta"| P4
```

O objetivo é poder gravar uma versão nova no sistema parado sem mexer no que
está em uso. O desenho já existe; essa atualização ainda não (seção 12). O que já
existe é a recuperação por TFTP, que regrava o sistema selecionado (seção 9).

`/etc`, `/home` e `/var` pertencem a cada sistema. Só a `/data` aparece nos dois.

## 9. O boot do Raspberry Pi

```mermaid
flowchart TD
    G["firmware da GPU<br/>lê config.txt e cmdline.txt"] --> U["U-Boot<br/>carregado com o nome kernel8.img"]
    U --> S["boot.scr"]
    S --> Q{"got_part definida?"}
    Q -->|não| D["grava got_part=2"]
    Q -->|sim| V["usa o valor salvo"]
    D --> KL["carrega /boot/Image da partição got_part"]
    V --> KL
    KL --> KR["kernel com root=/dev/mmcblk0p2 ou p3"]
    KR --> SY["systemd"]
    SY --> SV["SSH, got-app e console serial"]
```

Trocar de sistema pelo Linux:

```bash
fw_printenv got_part
fw_setenv got_part 3 && reboot
```

Não há retorno automático. Se o sistema escolhido não iniciar, a troca é feita
pela serial, no prompt do U-Boot. Veja o [uboot-ab.md](uboot-ab.md).

### Recuperar por TFTP

Se nenhum sistema iniciar, dá para regravar um deles pela rede, sem tirar o
cartão. O PC serve o `system.img.gz` com um servidor TFTP, como o tftpd64, e na
serial do Pi, no prompt `GOT>`:

```
run got_update
```

O comando grava **por cima do sistema indicado em `got_part`** e reinicia. O outro
sistema e a `/data` não mudam. No U-Boot, o Pi nasce com o IP `192.168.100.1` e
espera o PC em `192.168.100.2`.

O passo a passo, com a preparação do PC, está na
[seção 10 do uboot-ab.md](uboot-ab.md#10-recuperar-o-sistema-por-tftp).

## 10. O que faz cada arquivo

Todos os arquivos versionados, menos os de `docs/`, já listados no início. Aqui,
"build" é o diretório `build/poky-env/build-<target>`.

### 10.1 Quem usa quem

```mermaid
flowchart TD
    IE["init-environment"] --> JS["got-master.conf.json"]
    ST["setup-target-env"] --> TP["templates/rpi3<br/>bblayers.conf e local.conf"]
    TP --> LY["layer.conf"]
    TP --> FR["root-login-with-<br/>empty-password.conf"]
    TP --> DC["got.conf"]
    DC --> AB["got-ab-rpi3.inc"]
    AB --> WK["got-ab-rpi3.wks"]
    IS["got-image-server.bb"] --> IM["got-image.bb"]
    IM --> APP["got-app_1.0.bb"]
    IM --> GR["got-release.bbclass"]
    AB -->|"lista de arquivos"| GR
    BA["rpi-u-boot-scr.bbappend"] --> BC["boot.cmd.in"]
    BC -->|"vira boot.scr"| WK
    UB["u-boot_%.bbappend"] --> UC["got.cfg e got.env"]
    UC -->|"viram u-boot.bin"| WK
```

### 10.2 Raiz do repositório

#### `init-environment`

Instala o ambiente. Roda uma vez por clone do projeto. Em ordem, ele:

1. lê as opções: `-f` reinstala e `-h` mostra a ajuda;
2. com `-f`, apaga `bitbake/` e `build/`, com tudo o que há dentro;
3. clona o BitBake em `bitbake/`, se ainda não existir;
4. chama o `bitbake-setup`, que lê o `got-master.conf.json` e baixa as camadas em
   `build/poky-env/layers`;
5. grava o perfil `/etc/apparmor.d/bitbake`, que autoriza o BitBake a usar
   *user namespaces*. Este passo usa `sudo`;
6. mostra como ativar um target.

O `set -Eeuo pipefail` no início faz o script parar no primeiro erro. As
configurações globais do `bitbake-setup` são substituídas por um arquivo vazio
temporário, para que as preferências pessoais de quem instala não interfiram.

Estas variáveis de ambiente mudam o comportamento:

| Variável | Padrão | Função |
|---|---|---|
| `BITBAKE_BRANCH` | `master` | branch do BitBake clonado em `bitbake/` |
| `CONFIG_TEMPLATE` | `config/got-master.conf.json` | manifesto a usar |
| `BITBAKE_CONFIG` | `got` | configuração escolhida dentro do manifesto |
| `DISTRO`, `MACHINE` | `distro/got`, `machine/qemux86-64` | valores do build criado pelo `bitbake-setup` |
| `SETUP_DIR_NAME` | `poky-env` | nome da pasta dentro de `build/` |

- `DISTRO` e `MACHINE` só afetam `build/poky-env/build`, que o projeto não usa.
  Os targets têm os próprios valores, nos templates.
- Não mude o `SETUP_DIR_NAME`: o `setup-target-env` e o `setup-qemu-env` contam
  com `poky-env`.

#### `setup-target-env`

Ativa um target no terminal atual:

```bash
source ./setup-target-env rpi3
```

- Precisa do `source`, porque muda variáveis do terminal. Executado direto, ele
  avisa e sai.
- Sem argumento, usa o `qemu`. Se o target não existir, lista os disponíveis.
- Aponta o `TEMPLATECONF` para `conf/templates/<target>` e chama o
  `oe-init-build-env` do Yocto, que cria o build (se preciso) e entra nele.

#### `setup-qemu-env`

Faz o mesmo, sempre com o target `qemu`. Equivale a
`source ./setup-target-env qemu`.

#### `README.md`

Página inicial do repositório, em inglês: instalação, primeiro build e AppArmor.

#### `.gitignore`

Mantém fora do git o que é baixado ou gerado: `bitbake/`, `build/` e
`yocto-venv/`.

### 10.3 Configuração do ambiente

#### `config/got-master.conf.json`

É o manifesto lido pelo `bitbake-setup`. Tem duas partes:

- **`sources`**: os cinco repositórios, com endereço (`uri`), branch e o commit
  exato (`rev`).
- **`bitbake-setup`**: como montar o ambiente.

| Campo | Função |
|---|---|
| `bb-layers` | camadas baixadas que entram no build |
| `bb-layers-file-relative` | a `meta-got`, usada direto deste repositório |
| `oe-fragments-one-of` | máquinas e distros que podem ser escolhidas |
| `configurations` | o nome `got`, usado pelo `init-environment` |

Os `rev` garantem que todos compilem as mesmas versões. O `yocto-docs` é só a
documentação do Yocto e não entra na imagem.

### 10.4 A camada `meta-got`

Os caminhos das seções 10.4 a 10.9 são relativos a `layers/meta-got`.

#### `conf/layer.conf`

Identifica a pasta como uma camada do BitBake:

| Variável | Valor | Função |
|---|---|---|
| `LAYERNAME` | `meta-got` | nome da camada |
| `LAYERVERSION` | `1` | versão do formato da camada |
| `LAYERSERIES_COMPAT` | `garburn` | versão do Yocto com que é compatível |
| `LAYERDEPENDS` | `oe-core meta-yocto-poky` | camadas de que precisa |

O `LAYERDEPENDS` também define a ordem: por depender da `meta-poky`, a
`meta-got` é consultada antes dela. Por isso o `got.conf` pode incluir o
`poky.conf` e os nossos arquivos substituem os dela.

#### `README`

Apresentação da camada, em inglês: dependências, conteúdo, uso e licença.

#### `COPYING.MIT`

Texto da licença MIT, que vale para as receitas e configurações da camada. O
`got-app` tem outra licença (seção 10.7).

### 10.5 Distro

#### `conf/distro/got.conf`

Define a distro `got`. É lido quando `DISTRO = "got"`.

| Linha | Efeito |
|---|---|
| `require conf/distro/poky.conf` | começa com tudo o que a distro `poky` define |
| `DISTRO`, `DISTRO_NAME`, `DISTRO_VERSION`, `DISTRO_CODENAME` | nome e versão do sistema |
| `MAINTAINER` | responsável pela distro |
| `INIT_MANAGER = "systemd"` | usa o systemd para iniciar o sistema e os serviços |
| `hostname:pn-base-files = "got"` | nome do computador na rede. Sem ela, seria o nome da máquina |
| `PACKAGE_CLASSES = "package_rpm"` | gera pacotes RPM |
| `require ...got-ab-rpi3.inc` | inclui o layout A/B |

O sufixo `:pn-base-files` aplica a variável só à receita `base-files`, que cria
o `/etc/hostname`.

#### `conf/distro/include/got-ab-rpi3.inc`

Liga o sistema A/B no Raspberry Pi 3. Todas as variáveis terminam em
`:raspberrypi3-64`, então as outras máquinas não são afetadas.

| Variável | Efeito |
|---|---|
| `WKS_FILE` | usa o nosso desenho de partições |
| `RPI_EXTRA_IMAGE_BOOT_FILES` | põe o U-Boot (com o nome `kernel8.img`) e o `boot.scr` na partição de boot |
| `CMDLINE_ROOTFS` | tira o `root=` fixo do `cmdline.txt`; quem o acrescenta é o `boot.scr` |
| `MACHINE_ESSENTIAL_EXTRA_RDEPENDS` | instala o kernel dentro do sistema e os comandos `fw_printenv` e `fw_setenv` |
| `GOT_RELEASE_FILES` | arquivos copiados para `release/`, além do `.img` |
| `GOT_RELEASE_DEPENDS` | tarefas que precisam terminar antes dessa cópia |
| `GOT_RELEASE_SYSTEM_PART` | partição do `.img` que vira o `system.img.gz`: a `2` |

A explicação completa está em [particionamento-ab.md](particionamento-ab.md).

#### `conf/fragments/yocto/root-login-with-empty-password.conf`

Fragmento: um `.conf` pequeno que cada target liga pelo nome, em `OE_FRAGMENTS`.
Acrescenta três recursos à imagem:

| Recurso | Efeito |
|---|---|
| `empty-root-password` | o `root` fica com a senha vazia |
| `allow-empty-password` | os serviços de login, como o SSH, aceitam senha vazia |
| `allow-root-login` | o SSH aceita o `root` |

É prático para desenvolver, mas dá controle total a qualquer um na rede. Para
desligar, tire a linha do fragmento no `local.conf`. Antes disso, configure outra
forma de entrar, senão ninguém consegue fazer login.

### 10.6 Targets

Cada pasta em `conf/templates` é um target. Os arquivos `.sample` são copiados
para o `conf/` do build **só quando ele é criado**. Depois disso, mudanças no
`.sample` não chegam ao build existente.

#### `conf/templates/rpi3/local.conf.sample`

| Linha | Efeito |
|---|---|
| `MACHINE ??= "raspberrypi3-64"` | compila para o Pi 3 em 64 bits |
| `DISTRO = "got"` | usa a nossa distro |
| `ENABLE_UART = "1"` | liga a serial nos pinos 8 e 10. O U-Boot do Pi 3 precisa dela |
| `RPI_EXTRA_CONFIG = "dtoverlay=disable-bt"` | desliga o Bluetooth e dá à serial a UART estável (PL011). Com a outra, o texto sai embaralhado |
| `RPI_USE_U_BOOT = "1"` | inicia pelo U-Boot, necessário para escolher entre A e B |
| `LICENSE_FLAGS_ACCEPTED` | aceita a licença do firmware de Wi-Fi e Bluetooth |
| `EXTRA_IMAGE_FEATURES` | instala o servidor OpenSSH |
| `OE_FRAGMENTS` (root sem senha) | liga o fragmento da seção 10.5 |
| `OE_FRAGMENTS` (`sstate-mirror-cdn`) | baixa do Yocto partes já compiladas, para acelerar o build |

#### `conf/templates/rpi3/bblayers.conf.sample`

Lista as camadas do build: `openembedded-core`, `meta-yocto-bsp`, `meta-poky`,
`meta-raspberrypi` e `meta-got`. O marcador `##OEROOT##` é trocado pelo caminho
da `openembedded-core` quando o arquivo é copiado.

#### `conf/templates/qemu/local.conf.sample`

Igual ao do `rpi3`, sem os ajustes do Raspberry Pi: `MACHINE` é `qemux86-64`, com
a distro `got`, o OpenSSH e os mesmos dois fragmentos.

#### `conf/templates/qemu/bblayers.conf.sample`

As mesmas camadas do `rpi3`, menos a `meta-raspberrypi`.

#### `conf/templates/default/local.conf.sample`

Só tem comentários: não define máquina nem distro. Nenhum script do projeto usa o
`default` sozinho, mas ele aparece na lista de targets.

#### `conf/templates/default/bblayers.conf.sample`

As mesmas camadas do `qemu`.

### 10.7 Aplicação `got-app`

Ficam em `recipes-apps/got-apps`.

#### `got-app_1.0.bb`

A receita que compila e instala o programa. O nome do arquivo já define o pacote
(`got-app`) e a versão (`1.0`).

| Parte | Função |
|---|---|
| `SUMMARY`, `DESCRIPTION` | descrição do pacote |
| `LICENSE`, `NO_GENERIC_LICENSE` | licença própria, cujo texto está no arquivo `LICENSE` |
| `LIC_FILES_CHKSUM` | código de verificação da licença. Se o texto mudar, o build falha até o código ser atualizado |
| `SRC_URI` | os três arquivos de `files/` |
| `S = "${UNPACKDIR}"` | o código fica direto na pasta para onde foi copiado |
| `inherit systemd` | acrescenta o suporte a serviços |
| `SYSTEMD_SERVICE`, `SYSTEMD_AUTO_ENABLE` | qual é o serviço, e que ele inicia no boot |
| `do_compile` | compila o `got-app.c` com o compilador da placa |
| `do_install` | instala o programa em `/usr/bin` e o serviço na pasta do systemd |

#### `files/got-app.c`

O programa de teste. Escreve uma mensagem de início e o número do processo, e
depois a hora a cada 10 segundos, sem parar. O `fflush` faz cada linha aparecer
no log na hora.

#### `files/got-app.service`

Diz ao systemd como rodar o programa:

| Linha | Efeito |
|---|---|
| `After=network.target` | inicia depois da rede básica |
| `ExecStart=/usr/bin/got-app` | o que executar |
| `Restart=always`, `RestartSec=5` | se parar, reinicia depois de 5 segundos |
| `WantedBy=multi-user.target` | faz parte do boot normal |

#### `files/LICENSE`

Licença proprietária do `got-app`: não permite copiar, distribuir nem modificar
sem autorização.

### 10.8 Imagens e pasta `release`

#### `recipes-core/images/got-image.bb`

A imagem básica.

| Linha | Efeito |
|---|---|
| `inherit core-image` | parte da imagem mínima do Yocto |
| `inherit ... got-release` | acrescenta a cópia para `release/` |
| `IMAGE_INSTALL:append = " got-app"` | instala o `got-app` |
| `IMAGE_FSTYPES:append:qemuall = " ext4"` | no QEMU, gera também um `ext4` sem compressão |
| `QB_DEFAULT_FSTYPE:qemuall = "ext4"` | faz o `runqemu` usar esse `ext4` |

As duas últimas existem porque o `runqemu` não inicia imagens `.zst` com
permissão de escrita.

#### `recipes-core/images/got-image-server.bb`

A imagem do servidor caseiro. Inclui a `got-image.bb` com `require` e muda só o
nome e a descrição. Por enquanto o conteúdo é o mesmo; os pacotes do servidor
entram aqui, com `IMAGE_INSTALL:append`.

#### `classes-recipe/got-release.bbclass`

Cria a tarefa `do_got_release`, que roda no fim do build e:

1. esvazia `release/<imagem>`, no build;
2. copia os arquivos de `GOT_RELEASE_FILES`;
3. descompacta o `.wic.bz2` como `<imagem>.img`. Os trechos só com zeros não
   ocupam espaço no disco;
4. recorta do `.img` a partição de `GOT_RELEASE_SYSTEM_PART` e a compacta como
   `system.img.gz`;
5. mostra o caminho da pasta.

| Variável | Função |
|---|---|
| `GOT_RELEASE_DIR` | pasta de destino |
| `GOT_RELEASE_FILES` | o que copiar. Vazia, a tarefa é removida; é o caso do `qemu` |
| `GOT_RELEASE_DEPENDS` | tarefas que geram esses arquivos |
| `GOT_RELEASE_SYSTEM_PART` | número da partição. Vazia, o `system.img.gz` não é gerado |

A tarefa roda sempre (`nostamp`), mesmo se a imagem não mudou. Assim, se você
apagar a pasta, o próximo build a refaz.

### 10.9 Partições e boot do Raspberry Pi

#### `files/wic/got-ab-rpi3.wks`

O desenho do cartão. Cada linha `part` cria uma partição: boot (256 MB), sistema
A (2 GB), sistema B (2 GB) e `/data` (512 MB). A ordem importa, porque o
`boot.cmd.in` conta com os sistemas nas partições 2 e 3.

Cada opção está explicada em [particionamento-ab.md](particionamento-ab.md).

#### `dynamic-recipes/meta-raspberrypi/recipes-bsp/rpi-u-boot-scr/rpi-u-boot-scr.bbappend`

Altera a receita `rpi-u-boot-scr`, da `meta-raspberrypi`, sem copiá-la. A única
linha põe a nossa pasta `files` em primeiro lugar na busca, e com isso o nosso
`boot.cmd.in` substitui o original.

Está em `dynamic-recipes/meta-raspberrypi` para só ser lido quando essa camada
faz parte do build.

#### `dynamic-recipes/meta-raspberrypi/recipes-bsp/rpi-u-boot-scr/files/raspberrypi3-64/boot.cmd.in`

O script que o U-Boot executa. Durante o build ele é convertido em `boot.scr`. Em
ordem, ele:

1. pega a linha de comando do kernel que o firmware preparou;
2. se `got_part` não existir, define `2` (sistema A) e salva;
3. ajusta onde o device tree pode ficar na memória;
4. acrescenta `root=/dev/mmcblk0p<got_part>`;
5. carrega o `/boot/Image` dessa partição e inicia o kernel.

Ele é comum aos dois sistemas: um erro aqui impede os dois de iniciar. O
[uboot-ab.md](uboot-ab.md) explica cada linha.

#### `recipes-bsp/u-boot/u-boot_%.bbappend`

Transforma o U-Boot no do projeto, só na `raspberrypi3-64`: acrescenta o `got.cfg`
e o `got.env` e põe `-got` na versão. A receita continua com o nome `u-boot`,
porque a `meta-raspberrypi` o usa para montar o cartão.

#### `recipes-bsp/u-boot/got-uboot/got.cfg`

As opções de compilação do U-Boot que mudam em relação ao padrão do Raspberry Pi:
o prompt `GOT>`, a pilha de rede e os IPs iniciais do Pi e do servidor TFTP.

#### `recipes-bsp/u-boot/got-uboot/got.env`

As variáveis iniciais do U-Boot: as do Raspberry Pi mais o `got_update`, o comando
de recuperação por TFTP. Um `uboot.env` já salvo no cartão as substitui.

A [seção 10 do uboot-ab.md](uboot-ab.md#10-recuperar-o-sistema-por-tftp) explica
cada opção e cada comando desses três arquivos.

## 11. Mudanças comuns

| Para | Edite |
|---|---|
| incluir um programa em todas as imagens | `IMAGE_INSTALL` na `got-image.bb` |
| incluir um programa só no servidor | `IMAGE_INSTALL` na `got-image-server.bb` |
| criar um programa próprio | nova receita em `recipes-apps`, como a `got-app` |
| mudar hostname, init ou formato de pacote | `conf/distro/got.conf` |
| mudar o tamanho das partições | `files/wic/got-ab-rpi3.wks` |
| mudar o script de boot | `boot.cmd.in`, em `dynamic-recipes/meta-raspberrypi` |
| mudar os IPs iniciais ou as opções do U-Boot | `recipes-bsp/u-boot/got-uboot/got.cfg` |
| mudar os comandos do U-Boot | `recipes-bsp/u-boot/got-uboot/got.env` |
| mudar os arquivos da pasta `release` | `GOT_RELEASE_FILES` no `got-ab-rpi3.inc` |
| atualizar as camadas | `rev` no `config/got-master.conf.json` |

Exemplo, para pôr o `rsync` só no servidor:

```bitbake
IMAGE_INSTALL:append = " rsync"
```

O espaço depois das aspas é necessário: o `:append` não separa os nomes sozinho.

### Adicionar um target

1. Crie `conf/templates/<target>` com `local.conf.sample` e
   `bblayers.conf.sample`. Copiar os do `qemu` é um bom começo.
2. Defina a `MACHINE` e `DISTRO = "got"` no `local.conf.sample`.
3. Se a placa usar outra camada, inclua-a no `bblayers.conf.sample` e no
   `config/got-master.conf.json`, com a versão fixada.
4. Ponha os ajustes da placa em um `.inc` da distro, com o sufixo da máquina,
   como no `got-ab-rpi3.inc`.
5. Ative com `source ./setup-target-env <target>`.

O layout A/B não vem junto: ele foi escrito para o Pi 3.

## 12. Situação atual

| Item | Estado |
|---|---|
| boot pelo U-Boot, partições A/B e troca manual | testado em um Pi 3 B+ |
| recuperação por TFTP (`got_update`) | testada em um Pi 3 B+ |
| versões das camadas fixadas | pronto |
| pasta `release` | pronta; o `.img` gerado ainda não foi iniciado na placa |
| `got-image-server` e hostname `got` | ainda não testados na placa |

Próximas etapas, ainda não iniciadas:

```mermaid
flowchart LR
    A["dados persistentes<br/>chaves SSH, rede e<br/>configuração em /data"] --> B["atualização pela web<br/>grava no sistema parado"]
    B --> C["segurança<br/>senha ou chave no SSH,<br/>atualização assinada"]
    C --> D["retorno automático<br/>se o sistema novo falhar"]
```

### Limitações conhecidas

- O `root` entra sem senha, inclusive por SSH.
- Os device trees ficam em `p1` e são comuns aos dois sistemas. Um kernel novo
  que exija outro device tree afeta também o sistema antigo.
- Só existe uma cópia do `uboot.env`. Faltar energia durante a gravação pode
  corrompê-lo; nesse caso, o boot volta ao sistema A.
- A recuperação por TFTP não atualiza a `p1` (U-Boot e device trees) e não confere
  se a imagem cabe na partição.
- Gravar o cartão de novo apaga a `/data`.

## 13. Glossário

| Termo | Significado |
|---|---|
| Yocto | conjunto de ferramentas para montar um Linux sob medida |
| BitBake | o programa que lê as receitas e executa o build |
| camada (*layer*) | diretório de receitas e configurações sobre um assunto |
| receita (`.bb`) | instruções para compilar e instalar um programa |
| `.bbappend` | alteração em uma receita de outra camada |
| target | combinação de máquina e configuração, em `conf/templates` |
| rootfs | os arquivos do sistema que vão para a partição raiz |
| `wic` | ferramenta que monta a imagem do cartão a partir de um `.wks` |
| device tree (`.dtb`) | descrição do hardware que o kernel recebe no boot |
