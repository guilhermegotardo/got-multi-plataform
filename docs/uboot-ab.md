# U-Boot: como o sistema A ou B é escolhido

O que o projeto acrescentou ao boot do target `rpi3` para iniciar um dos dois
sistemas do cartão. O desenho das partições está em
[particionamento-ab.md](particionamento-ab.md).

A recuperação do sistema pela rede, sem tirar o cartão, está na
[seção 10](#10-recuperar-o-sistema-por-tftp).

## 1. A ideia

Uma única variável do U-Boot decide tudo:

| `got_part` | Partição | Sistema |
|---|---|---|
| `2` | `mmcblk0p2` | A (padrão) |
| `3` | `mmcblk0p3` | B |

O valor é o próprio número da partição. A 1 é a de boot, por isso os sistemas
começam na 2.

O script não decide se um sistema está bom ou ruim: ele inicia a partição
indicada. Não há retorno automático para o outro sistema.

## 2. A sequência de boot

```
 firmware da GPU     lê config.txt e cmdline.txt em p1
        │            carrega o kernel8.img, que na verdade é o U-Boot
        │
 U-Boot              lê as variáveis salvas em p1 (uboot.env)
        │            espera 2 s por uma tecla e roda "bootflow scan"
        │
 boot.scr            encontrado em p1; é o nosso script
        │            lê got_part e carrega /boot/Image de p2 ou p3
        │
 kernel              monta como raiz a partição indicada em root=
```

## 3. Os arquivos

Em `layers/meta-got/dynamic-recipes/meta-raspberrypi/recipes-bsp/rpi-u-boot-scr`:

| Arquivo | Função |
|---|---|
| `rpi-u-boot-scr.bbappend` | faz a receita do `meta-raspberrypi` usar o nosso script |
| `files/raspberrypi3-64/boot.cmd.in` | o script |

A pasta `dynamic-recipes/meta-raspberrypi` só é lida quando a camada
`meta-raspberrypi` está no build. No target `qemu` ela é ignorada.

O `.bbappend` tem uma única linha de código:

```bitbake
FILESEXTRAPATHS:prepend := "${THISDIR}/files:"
```

Ela põe a nossa pasta `files` antes da original na busca. Como o script está em
uma subpasta com o nome da máquina, só substitui o original na `raspberrypi3-64`.

### Do `boot.cmd.in` ao `boot.scr`

A receita troca os marcadores `@@...@@` e o `mkimage` converte o texto para o
formato que o U-Boot executa:

| Marcador | Valor no `rpi3` |
|---|---|
| `@@KERNEL_IMAGETYPE@@` | `Image` |
| `@@KERNEL_BOOTCMD@@` | `booti` |
| `@@RPI_SET_FDT_HIGH@@` | `1` |

## 4. O script, parte por parte

### Ler a linha de comando do firmware

```
fdt addr ${fdt_addr} && fdt get value bootargs /chosen bootargs
```

O firmware da GPU junta os próprios parâmetros com o `cmdline.txt` e guarda o
resultado no device tree, em `/chosen`. Esta linha copia esse texto para a
variável `bootargs`. Ele ainda não tem `root=`.

### Definir o padrão

```
if test -z "${got_part}"; then
    env delete devtype devnum distro_bootpart prefix
    setenv got_part 2
    saveenv
fi
```

Só roda quando `got_part` está vazia: em um cartão novo, ou com um `uboot.env`
antigo que não tinha a variável.

- `env delete` remove variáveis que o `bootflow scan` cria a cada boot. Sem isso,
  o `saveenv` as gravaria junto.
- `setenv` escolhe o sistema A.
- `saveenv` grava o `uboot.env` em `p1`. Assim o `fw_printenv` e o `fw_setenv`
  encontram o arquivo no Linux.

Nos outros boots nada é gravado.

### Proteger o device tree

```
if test @@RPI_SET_FDT_HIGH@@ = 1; then setenv fdt_high ${fdt_addr}; fi
```

Esta linha já existia no script original. Ela limita até onde o U-Boot pode
colocar o device tree na memória, para não cair na área reservada pelo kernel
(CMA).

### Informar a raiz

```
setenv bootargs "${bootargs} root=/dev/mmcblk0p${got_part}"
```

Com `got_part=3`, acrescenta `root=/dev/mmcblk0p3`. É isso que aparece em
`/proc/cmdline`.

### Carregar e iniciar o kernel

```
load mmc 0:${got_part} ${kernel_addr_r} /boot/Image && booti ${kernel_addr_r} - ${fdt_addr}
```

(já com os marcadores trocados)

- `load mmc 0:3` lê da partição 3 do cartão. O `load` aceita FAT e ext4; o
  script original usava `fatload`, que só lê FAT.
- `${kernel_addr_r}` é o endereço de memória onde o kernel é colocado.
- `&&` só segue se a leitura deu certo.
- `booti` inicia um kernel ARM de 64 bits. O `-` indica que não há initramfs, e
  `${fdt_addr}` é o device tree entregue pelo firmware.

O kernel e a raiz usam a mesma variável, então vêm sempre do mesmo sistema.

## 5. O que mudou em relação ao original

| | Original | GOT |
|---|---|---|
| kernel | na partição FAT | dentro de cada sistema |
| `root=` | fixo no `cmdline.txt` | acrescentado pelo script |
| escolha do sistema | não existe | `got_part` |
| criação do `uboot.env` | quando o arquivo não existe | quando `got_part` está vazia |

## 6. O `uboot.env`

É um arquivo de 16 KB (`0x4000`) em `p1`, compartilhado pelos dois sistemas. O
U-Boot e o Linux leem e gravam o mesmo arquivo:

| Lado | Onde está configurado |
|---|---|
| U-Boot | opções `CONFIG_ENV_FAT_*` e `CONFIG_ENV_SIZE` |
| Linux | `/etc/fw_env.config`: `/boot/uboot.env 0x0000 0x4000` |

Os dois tamanhos precisam ser iguais. O arquivo tem um checksum; se ele não
conferir, o U-Boot ignora o conteúdo e usa os valores de fábrica. Nesse caso
`got_part` volta a ser `2`.

Só existe uma cópia do arquivo. Faltar energia durante a gravação pode
corrompê-lo.

## 7. Usar

No Linux:

```bash
fw_printenv got_part
fw_setenv got_part 3 && reboot
```

Na serial, apertando uma tecla durante a contagem:

```
setenv got_part 3; boot            # só neste boot
setenv got_part 3; saveenv; boot   # permanente
```

Em um cartão novo, o `printenv` ainda não mostra `got_part` antes do primeiro
boot: quem cria a variável é o `boot.scr`.

## 8. Quando algo dá errado

| Sintoma | Motivo provável | O que fazer |
|---|---|---|
| `Unable to read "uboot.env"` | cartão novo | nada; o arquivo é criado no primeiro boot |
| `Card did not respond to voltage select! : -110` | o segundo controlador não tem cartão | nada |
| `EFI boot manager: Cannot load any image` | o U-Boot tenta EFI antes do script | nada |
| o kernel não é carregado | `got_part` inválida ou sistema sem `/boot/Image` | `setenv got_part 2; saveenv; boot` na serial |
| o kernel inicia, mas o sistema não sobe | sistema com defeito | escolher o outro pela serial |

## 9. Alterar o script

Edite o `boot.cmd.in` e gere só o `boot.scr`:

```bash
source ./setup-target-env rpi3
bitbake rpi-u-boot-scr
```

O arquivo sai em `tmp/deploy/images/raspberrypi3-64/boot.scr`, dentro do
diretório de build. Dá para copiá-lo para o Pi sem regravar o cartão:

```bash
scp tmp/deploy/images/raspberrypi3-64/boot.scr root@IP_DO_PI:/boot/
ssh root@IP_DO_PI "sync; reboot"
```

O `boot.scr` é compartilhado: um erro nele impede o boot dos dois sistemas.
Tenha a serial ligada ao testar, e guarde uma cópia do anterior.

## 10. Recuperar o sistema por TFTP

O comando `run got_update`, no prompt `GOT>`, baixa um sistema completo (kernel e
rootfs) de um PC e o grava **por cima do sistema indicado em `got_part`**. É o
último recurso, para quando o Linux não inicia mais. Ele só roda quando
digitado: nada no boot o chama.

```mermaid
flowchart LR
    B["bitbake got-image-server"] --> R["release/got-image-server/<br/>system.img.gz"]
    R --> T["PC: tftpd64<br/>192.168.100.2"]
    T -- "cabo de rede" --> M["Pi: memória<br/>192.168.100.1"]
    M -- "gzwrite" --> P["partição got_part<br/>p2 ou p3"]
    P --> X["reset"]
```

| Partição | O que acontece |
|---|---|
| a de `got_part` | apagada e regravada inteira, com tudo o que foi instalado ou configurado nela |
| a do outro sistema | não muda |
| `p1` (U-Boot, device trees, `uboot.env`) | não muda |
| `/data` | não muda |

### Os arquivos

Em `layers/meta-got/recipes-bsp/u-boot`:

| Arquivo | Função |
|---|---|
| `u-boot_%.bbappend` | acrescenta os dois arquivos abaixo à receita `u-boot`, só na `raspberrypi3-64`, e põe `-got` na versão |
| `got-uboot/got.cfg` | opções de compilação: prompt, rede e IPs iniciais |
| `got-uboot/got.env` | variáveis iniciais: as do Raspberry Pi e o `got_update` |

O `system.img.gz` é a partição 2 do `.img`, recortada e compactada pela classe
`got-release`. A variável `GOT_RELEASE_SYSTEM_PART`, no `got-ab-rpi3.inc`, diz
qual partição recortar.

### `got.cfg`, opção por opção

| Opção | Função |
|---|---|
| `CONFIG_ENV_SOURCE_FILE="got"` | usa o `got.env` como fonte das variáveis iniciais |
| `CONFIG_SYS_PROMPT="GOT> "` | texto do prompt |
| `CONFIG_NET_LEGACY=y` | usa a pilha de rede antiga do U-Boot, a única que tem as opções de IP abaixo |
| `# CONFIG_NET_LWIP is not set` | desliga a pilha nova, que a configuração do Pi liga por padrão |
| `CONFIG_TFTP_TSIZE=y` | mostra o download em uma barra de uma linha |
| `CONFIG_USE_IPADDR`, `CONFIG_IPADDR` | IP inicial do Pi: `192.168.100.1` |
| `CONFIG_USE_NETMASK`, `CONFIG_NETMASK` | máscara inicial: `255.255.255.0` |
| `CONFIG_USE_SERVERIP`, `CONFIG_SERVERIP` | IP inicial do PC: `192.168.100.2` |

A linha `# ... is not set` não é um comentário: é assim que se desliga uma opção.

Esses IPs valem só no U-Boot. O Linux tem a própria configuração de rede.

### `got.env`, passo a passo

A primeira linha, `#include`, traz as variáveis originais do Raspberry Pi. Depois
vem o comando:

```
got_update=
	tftpboot ${ramdisk_addr_r} system.img.gz &&
	part start mmc 0 ${got_part} got_start &&
	setexpr got_start ${got_start} * 200 &&
	gzwrite mmc 0 ${ramdisk_addr_r} ${filesize} 100000 ${got_start} &&
	reset
```

O `got_update` é uma variável que guarda uma lista de comandos, e o `run` executa
o que está nela. No `got.env` ela ocupa várias linhas, que começam com tabulação;
o U-Boot junta tudo em uma linha só.

As variáveis usadas, com os valores do cartão do projeto:

| Variável | Quem define | Valor |
|---|---|---|
| `ramdisk_addr_r` | `rpi.env`, do U-Boot | `0x05700000`, endereço livre na memória |
| `ipaddr`, `serverip` | `got.cfg` | IPs do Pi e do PC |
| `got_part` | `boot.scr`, no primeiro boot | `2` ou `3` |
| `filesize` | `tftpboot` | tamanho do arquivo baixado |
| `got_start` | o próprio `got_update` | início da partição |

**Todos os números são hexadecimais**, com ou sem `0x`. É o padrão destes comandos
do U-Boot.

#### 1. `tftpboot`: baixar para a memória

```
tftpboot ${ramdisk_addr_r} system.img.gz
```

| Argumento | Significado |
|---|---|
| `${ramdisk_addr_r}` | endereço da memória onde o arquivo é colocado |
| `system.img.gz` | nome do arquivo no servidor |

O Pi usa o IP de `ipaddr` e pede o arquivo ao PC de `serverip`. No fim, o comando
guarda em `filesize` quantos bytes recebeu. Apesar do nome, ele não inicia nada:
só baixa. O arquivo continua compactado, e o cartão ainda não foi tocado.

O nome `ramdisk_addr_r` vem do uso original desse endereço, que é carregar um
initramfs. Como o projeto não usa initramfs, a área está livre.

#### 2. `part start`: achar a partição

```
part start mmc 0 ${got_part} got_start
```

| Argumento | Significado |
|---|---|
| `mmc 0` | o cartão SD |
| `${got_part}` | número da partição, `2` ou `3` |
| `got_start` | nome da variável que recebe o resultado |

O comando lê a tabela de partições do cartão e responde em **setores** de 512
bytes. Assim o endereço não fica fixo no script: se o desenho do cartão mudar, o
valor acompanha.

O último argumento não leva `${}` porque é o nome da variável a preencher, e não
o valor dela.

#### 3. `setexpr`: converter setores em bytes

```
setexpr got_start ${got_start} * 200
```

O `setexpr` faz uma conta e guarda o resultado na variável do primeiro argumento.
Aqui ele multiplica por `200`, que em hexadecimal é 512, o tamanho do setor. A
conta é necessária porque o `part` responde em setores e o `gzwrite` espera bytes.

| `got_part` | Depois do `part start` | Depois do `setexpr` | Posição no cartão |
|---|---|---|---|
| `2` | `82000` | `10400000` | 260 MB |
| `3` | `482000` | `90400000` | 2308 MB |

#### 4. `gzwrite`: descompactar e gravar

```
gzwrite mmc 0 ${ramdisk_addr_r} ${filesize} 100000 ${got_start}
```

| Argumento | Significado |
|---|---|
| `mmc 0` | onde gravar: o cartão SD |
| `${ramdisk_addr_r}` | onde está o arquivo compactado, na memória |
| `${filesize}` | tamanho do arquivo compactado |
| `100000` | tamanho de cada bloco gravado: 1 MB |
| `${got_start}` | posição do cartão, em bytes, onde a gravação começa |

Ele descompacta um bloco, grava e passa ao próximo. É por isso que um sistema de
2 GB cabe em uma placa com 1 GB de memória: só o arquivo de cerca de 92 MB fica
inteiro na memória.

No fim, compara o CRC do que descompactou com o CRC guardado no `.gz`. Se forem
diferentes, termina com erro e o `reset` não roda. Nesse ponto a partição já foi
sobrescrita, então é preciso repetir o comando.

O `gzwrite` grava em uma posição do cartão e não conhece partições. É o
`got_start` que o faz cair no lugar certo.

#### 5. `reset`: reiniciar

Reinicia a placa. O `got_part` não mudou, portanto o `boot.scr` inicia o sistema
que acabou de ser gravado.

#### O `&&` entre os comandos

Só executa o próximo se o anterior deu certo. Se o download falhar ou `got_part`
estiver vazia, nada é gravado. Sem o `&&`, um download com falha gravaria o que
estivesse na memória por cima do sistema.

Fora isso não há verificações. Uma imagem maior que a partição invadiria a
seguinte: use só o `system.img.gz` gerado pelo build com o mesmo desenho de
partições do cartão.

### `u-boot_%.bbappend`, parte por parte

| Trecho | O que faz |
|---|---|
| `FILESEXTRAPATHS:prepend` | inclui a pasta `got-uboot` na busca de arquivos da receita |
| `SRC_URI:append:raspberrypi3-64` | acrescenta o `got.cfg` e o `got.env`. Arquivos `.cfg` são somados à configuração do U-Boot automaticamente |
| `UBOOT_LOCALVERSION` | põe `-got` no fim da versão mostrada no boot |
| `do_configure:prepend` | antes da configuração, copia o `got.env` para a pasta da placa no código do U-Boot, onde o `CONFIG_ENV_SOURCE_FILE` o procura |

O `%` no nome faz o arquivo valer para qualquer versão do U-Boot. A receita
continua se chamando `u-boot` porque a `meta-raspberrypi` usa esse nome para
montar o cartão.

### Como o `system.img.gz` é gerado

A tarefa `do_got_release`, da classe `got-release`, faz isso depois de criar o
`.img`:

1. lê na tabela de partições do `.img` o início e o tamanho da partição de
   `GOT_RELEASE_SYSTEM_PART`, que no Pi 3 é a `2`;
2. vai até esse ponto do `.img`;
3. copia a partição inteira, de 1 MB em 1 MB, para um arquivo compactado com
   gzip.

O arquivo sai de p2, mas serve também para p3: as duas têm o mesmo tamanho, e quem
define a raiz é o `boot.scr`, pelo `got_part`.

### Preparar o PC

1. Ligue o cabo de rede entre o PC e o Pi.
2. Na placa Ethernet do PC, configure o IP `192.168.100.2` e a máscara
   `255.255.255.0`, sem gateway.
3. Copie o `system.img.gz` de `release/got-image-server`, no diretório de build,
   para a pasta do tftpd64.
4. No tftpd64, selecione `192.168.100.2` em "Server interfaces".
5. Libere o TFTP no firewall do Windows. No PowerShell, como administrador:

```powershell
New-NetFirewallRule -DisplayName "TFTP GOT" -Direction Inbound -Protocol UDP -LocalPort 69 -RemoteAddress 192.168.100.1 -Action Allow -Profile Any
```

Se o Pi e o PC estiverem ligados a um roteador, confira antes se ele não usa o
`192.168.100.1`, que é o IP do Pi.

### Recuperar

Na serial, aperte uma tecla durante a contagem e rode:

```
printenv got_part
run got_update
```

Não desligue o Pi durante a gravação. Se ela for interrompida, aquele sistema não
inicia, mas o U-Boot continua funcionando: rode `run got_update` de novo ou
inicie o outro sistema, como na [seção 7](#7-usar).

Para regravar o outro sistema, mude `got_part` antes:

```
setenv got_part 3; saveenv; run got_update
```

O `saveenv` é necessário para que o Pi inicie nesse sistema depois do `reset`.

Para testar só a rede, sem gravar nada no cartão:

```
tftpboot ${ramdisk_addr_r} system.img.gz
```

### Trocar os IPs

Em um Pi, pela serial:

```
setenv ipaddr 192.168.100.50
setenv serverip 192.168.100.77
saveenv
```

Os dois precisam estar na mesma rede. Para mudar os valores com que todo cartão
novo nasce, edite o `got.cfg`.

### Alterar o `got.cfg` ou o `got.env`

Depois de editar, gere só o U-Boot:

```bash
source ./setup-target-env rpi3
bitbake -c deploy u-boot
```

No cartão, o U-Boot é o arquivo `kernel8.img` de `p1`. Para trocá-lo sem regravar
o cartão, a partir do diretório de build:

```bash
ssh root@IP_DO_PI "cp /boot/kernel8.img /boot/kernel8.bak"
scp tmp/deploy/images/raspberrypi3-64/u-boot.bin root@IP_DO_PI:/boot/kernel8.img
ssh root@IP_DO_PI "sync; reboot"
```

Ele é compartilhado pelos dois sistemas. Se não iniciar, ponha o cartão no PC e
renomeie o `kernel8.bak` para `kernel8.img`.

**Um `uboot.env` já salvo substitui todas as variáveis iniciais.** Por isso, em um
cartão em uso, os valores novos só aparecem depois de carregados uma vez, no
prompt `GOT>`:

```
env default got_update ipaddr netmask serverip
saveenv
```

### Problemas na recuperação

| Sintoma | Motivo provável | O que fazer |
|---|---|---|
| LEDs da rede apagados no Pi | o U-Boot não os acende | nada; veja o link com `mii read 1 1` |
| `PHY auto negotiation ... TIMEOUT` | sem link no cabo | conferir cabo e porta e tentar de novo |
| `ping failed` | o firewall do Windows bloqueia o ping | testar com o `tftpboot` |
| `ARP Retry count exceeded` | o PC não foi encontrado | conferir o IP da placa Ethernet do PC |
| `T T T T` | o PC foi encontrado, mas o TFTP não responde | liberar no firewall; conferir a interface no tftpd64 |
| `File not found` | falta o arquivo no servidor | pôr o `system.img.gz` na pasta do tftpd64 |
| `"got_update" not defined` | `uboot.env` salvo por um U-Boot anterior | `env default got_update ipaddr netmask serverip; saveenv` |
| baixa, mas não grava | `got_part` vazia | `setenv got_part 2; saveenv` e repetir |

No `mii read 1 1`, o link está ligado quando o último dígito é `4` a `7` ou `C` a
`F`, como em `79ED`.

O TFTP numera os blocos com 16 bits, e a contagem recomeça perto dos 96 MB. O
U-Boot trata isso. Se o `system.img.gz` passar desse tamanho e o download parar
ali, o suspeito é o servidor.
